// Bug reports: a Mac's snapshot is kept and mailed to the team, a mail that
// fails loses nothing, and the limits hold (internal/world/README.md).

import assert from "node:assert/strict";
import { test } from "node:test";
import { createApp, expire } from "../src/app.js";
import { BUG_REPORT_TO, bugMail, replyAddress, resendMailer, type BugMail } from "../src/bugs.js";
import * as L from "../src/limits.js";
import { ADMIN, CRON, IP_SALT, world } from "./helpers.js";

const w = world();

/** A zip's first bytes, padded: the server checks only that it starts as one. */
function zip(bytes = 64): Uint8Array {
  const z = new Uint8Array(bytes);
  z.set([0x50, 0x4b, 0x03, 0x04]);
  return z;
}

interface Sent { mails: BugMail[]; fail?: string; off?: boolean }

function appWith(sent: Sent, to?: string) {
  return createApp(async () => w.db, {
    adminToken: () => ADMIN, cronSecret: () => CRON, ipSalt: () => IP_SALT,
    mailer: () => (sent.off ? undefined : async (mail) => {
      if (sent.fail) throw new Error(sent.fail);
      sent.mails.push(mail);
    }),
    bugReportTo: () => to,
  });
}

async function report(app: ReturnType<typeof createApp>, meta: unknown, snapshot: Uint8Array | null = zip(), ip = "10.9.0.1") {
  const form = new FormData();
  if (meta !== undefined) form.set("meta", typeof meta === "string" ? meta : JSON.stringify(meta));
  if (snapshot) form.set("snapshot", new File([snapshot], "report.zip", { type: "application/zip" }));
  const res = await app.request("/v1/bug-reports", { method: "POST", headers: { "x-forwarded-for": ip }, body: form });
  return { status: res.status, body: (await res.json()) as any, headers: res.headers };
}

const meta = { note: "The face froze\nafter I plugged it in", contact: "Sam sam@example.com", app: "1.0.0", macos: "27.0", firmware: "1.0.0", device: "b00p-7f3a", connected: true };

test("a report is kept and mailed to the team, with the zip", async () => {
  const sent: Sent = { mails: [] };
  const r = await report(appWith(sent), meta, zip(2000));
  assert.equal(r.status, 201);
  assert.equal(r.body.ok, true);
  assert.equal(r.body.emailed, true);
  const [mail] = sent.mails;
  assert.equal(mail.to, BUG_REPORT_TO);
  assert.equal(mail.to, "mellowmachineslab@gmail.com");
  assert.equal(mail.replyTo, "sam@example.com");
  assert.equal(mail.subject, "Boop bug: The face froze (1.0.0)");
  assert.match(mail.text, /after I plugged it in/);
  assert.match(mail.text, /Firmware: 1\.0\.0/);
  assert.match(mail.text, /Device: b00p-7f3a/);
  assert.match(mail.text, new RegExp(r.body.id));
  assert.equal(mail.attachment.content.length, 2000);
  assert.match(mail.attachment.filename, /^boop-bug-report-[0-9a-f]{8}\.zip$/);
  const [row] = await w.db.query<any>("select note, contact, meta->>'device' as device, bytes, emailed_at is not null as emailed, email_error, octet_length(snapshot)::int as n from bug_reports");
  assert.deepEqual(row, { note: meta.note, contact: meta.contact, device: "b00p-7f3a", bytes: 2000, emailed: true, email_error: null, n: 2000 });
});

test("BUG_REPORT_TO sends it elsewhere", async () => {
  const sent: Sent = { mails: [] };
  await report(appWith(sent, "elsewhere@example.com"), meta);
  assert.equal(sent.mails[0].to, "elsewhere@example.com");
});

test("a mail that fails, or no mail set up, still keeps the report", async () => {
  const saved = console.error;
  console.error = () => {};
  try {
    const failed = await report(appWith({ mails: [], fail: "the domain is not verified" }), meta);
    assert.deepEqual([failed.status, failed.body.emailed], [201, false]);
  } finally {
    console.error = saved;
  }
  const off = await report(appWith({ mails: [], off: true }), {});
  assert.deepEqual([off.status, off.body.emailed], [201, false]);
  const rows = await w.db.query<any>("select email_error, emailed_at from bug_reports order by email_error");
  assert.deepEqual(rows.map((r) => [r.email_error, r.emailed_at]), [["no mail is set up", null], ["the domain is not verified", null]]);
});

test("the owner lists the reports and takes one's zip, with the admin token", async () => {
  const app = appWith({ mails: [], off: true });
  const z = zip(300);
  z[299] = 7;
  const { body } = await report(app, meta, z);
  assert.equal((await app.request("/v1/admin/bug-reports")).status, 401);
  assert.equal((await app.request(`/v1/admin/bug-reports/${body.id}`)).status, 401);
  const auth = { headers: { authorization: `Bearer ${ADMIN}` } };
  const list = (await (await app.request("/v1/admin/bug-reports", auth)).json()) as any;
  assert.equal(list.reports.length, 1);
  assert.equal(list.reports[0].id, body.id);
  assert.equal(list.reports[0].note, meta.note);
  assert.equal(list.reports[0].meta.app, "1.0.0");
  assert.equal(list.reports[0].emailed, false);
  assert.match(list.reports[0].at, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
  const one = await app.request(`/v1/admin/bug-reports/${body.id}`, auth);
  assert.equal(one.headers.get("content-type"), "application/zip");
  assert.deepEqual(new Uint8Array(await one.arrayBuffer()), z);
  assert.equal((await app.request(`/v1/admin/bug-reports/${crypto.randomUUID()}`, auth)).status, 404);
  assert.equal((await app.request("/v1/admin/bug-reports/nothing", auth)).status, 404);
});

test("what isn't a report is refused", async () => {
  const app = appWith({ mails: [] });
  assert.equal((await report(app, meta, null)).status, 400, "no snapshot");
  assert.equal((await report(app, meta, new Uint8Array(100))).status, 400, "not a zip");
  assert.equal((await report(app, "not json")).status, 400);
  assert.equal((await report(app, "[1]")).status, 400);
  assert.equal((await report(app, { note: "x".repeat(L.BUG_REPORT_META_BYTES) })).status, 400, "meta too long");
  assert.equal((await report(app, meta, zip(L.BUG_REPORT_ZIP_BYTES + 1))).status, 413);
  const json = await app.request("/v1/bug-reports", { method: "POST", headers: { "content-type": "application/json" }, body: "{}" });
  assert.equal(json.status, 400);
  assert.equal((await w.db.query("select 1 from bug_reports")).length, 0);
  // Every other route keeps its small limit.
  const big = await w.call("POST", "/v1/buddies", { body: { name: "x".repeat(20_000) } });
  assert.equal(big.status, 413);
});

test("a zip up to the limit is taken, and a note or contact is cut to its length", async () => {
  const sent: Sent = { mails: [] };
  const r = await report(appWith(sent), { note: "n".repeat(L.BUG_REPORT_NOTE_CHARS + 50), contact: "c".repeat(500), odd: "a\u0000b" }, zip(L.BUG_REPORT_ZIP_BYTES));
  assert.equal(r.status, 201);
  const [row] = await w.db.query<any>("select length(note)::int as note, length(contact)::int as contact, meta->>'odd' as odd, bytes from bug_reports");
  assert.deepEqual(row, { note: L.BUG_REPORT_NOTE_CHARS, contact: L.BUG_REPORT_CONTACT_CHARS, odd: "ab", bytes: L.BUG_REPORT_ZIP_BYTES });
  assert.equal(sent.mails[0].replyTo, undefined);
});

test("at most a few reports from one address in an hour, and a day's mails are capped", async () => {
  const sent: Sent = { mails: [] };
  const app = appWith(sent);
  for (let i = 0; i < L.BUG_REPORTS_PER_IP_PER_HOUR; i++) assert.equal((await report(app, meta)).status, 201);
  const over = await report(app, meta);
  assert.equal(over.status, 429);
  assert.ok(Number(over.headers.get("retry-after")) > 0);
  assert.equal((await report(app, meta, zip(), "10.9.0.2")).status, 201, "another address is its own");
  await w.db.query("update bug_reports set at = at - interval '61 minutes'");
  assert.equal((await report(app, meta)).status, 201, "an hour on");

  await w.db.query("truncate bug_reports");
  await w.db.query(
    `insert into bug_reports (id, ip_hash, snapshot, bytes, emailed_at)
     select gen_random_uuid(), '\\x00', '\\x00', 1, now() from generate_series(1, $1::int)`,
    [L.BUG_REPORT_EMAILS_PER_DAY],
  );
  sent.mails = [];
  const capped = await report(app, meta);
  assert.deepEqual([capped.status, capped.body.emailed, sent.mails.length], [201, false, 0]);
});

test("reports go after their days", async () => {
  await report(appWith({ mails: [], off: true }), meta);
  await report(appWith({ mails: [], off: true }), meta);
  await w.db.query("update bug_reports set at = now() - make_interval(days => $1) where id = (select id from bug_reports limit 1)", [L.BUG_REPORTS_KEPT_DAYS + 1]);
  assert.equal((await expire(w.db)).bug_reports, 1);
  assert.equal((await w.db.query("select 1 from bug_reports")).length, 1);
});

test("the mail: a subject on one line, a reply address only when one was given", () => {
  const mail = bugMail({ id: "0123456789abcdef", note: "\n  Bcc: x@y.z\r\nSecond", contact: "", meta: { app: "1.0\r\nX: y", left_out: ["transcript"] }, snapshot: zip(), to: "t@example.com" });
  assert.ok(!/[\r\n]/.test(mail.subject));
  assert.equal(mail.subject, "Boop bug: Bcc: x@y.z (1.0 X: y)");
  assert.match(mail.text, /Left out to fit: \["transcript"\]/);
  assert.match(mail.text, /\(no contact given\)/);
  assert.equal(bugMail({ id: "0123456789", note: "", contact: "", meta: {}, snapshot: zip(), to: "t@example.com" }).subject, "Boop bug: no words");
  assert.equal(replyAddress("Sam <sam@example.com>"), undefined, "nothing a header could be broken by");
  assert.equal(replyAddress("call me"), undefined);
  assert.equal(replyAddress("  sam@example.com "), "sam@example.com");
});

test("Resend gets the mail with the zip as base64, and its refusal is the error", async () => {
  const calls: { url: string; init: RequestInit }[] = [];
  let status = 200;
  const fetcher = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return new Response(JSON.stringify(status === 200 ? { id: "x" } : { message: "nope" }), { status });
  }) as unknown as typeof fetch;
  const mail = bugMail({ id: "0123456789", note: "Hi", contact: "sam@example.com", meta: {}, snapshot: zip(30), to: "t@example.com" });
  await resendMailer("re_test", fetcher)(mail);
  assert.equal(calls[0].url, "https://api.resend.com/emails");
  assert.equal((calls[0].init.headers as Record<string, string>).Authorization, "Bearer re_test");
  const body = JSON.parse(calls[0].init.body as string);
  assert.deepEqual([body.to, body.reply_to, body.from], ["t@example.com", "sam@example.com", "Boop bug reports <bugs@adoptaboop.com>"]);
  assert.equal(Buffer.from(body.attachments[0].content, "base64").length, 30);
  status = 422;
  await assert.rejects(resendMailer("re_test", fetcher)(mail), /nope/);
});
