// Bug reports: a Mac sends its person's words and a snapshot, the server
// keeps both and mails them to the team. The mail goes through Resend's
// HTTP API, from the domain the website already sends from. With no
// RESEND_API_KEY a report is only kept, and the admin routes hand it out.

import * as L from "./limits.js";

/** Where reports go unless BUG_REPORT_TO says otherwise. */
export const BUG_REPORT_TO = "mellowmachineslab@gmail.com";
/** Who they're from: the domain is verified in Resend for the website. */
export const BUG_REPORT_FROM = "Boop bug reports <bugs@adoptaboop.com>";

export interface BugMail {
  to: string;
  from: string;
  replyTo?: string;
  subject: string;
  text: string;
  attachment: { filename: string; content: Uint8Array };
}

/** Sends one mail, or throws with why not. */
export type SendMail = (mail: BugMail) => Promise<void>;

/** Resend's `POST /emails`, with the zip attached. */
export function resendMailer(apiKey: string, fetcher: typeof fetch = fetch): SendMail {
  return async (mail) => {
    const response = await fetcher("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from: mail.from,
        to: mail.to,
        ...(mail.replyTo && { reply_to: mail.replyTo }),
        subject: mail.subject,
        text: mail.text,
        attachments: [{ filename: mail.attachment.filename, content: Buffer.from(mail.attachment.content).toString("base64") }],
      }),
    });
    if (!response.ok) {
      const payload = (await response.json().catch(() => null)) as { message?: string } | null;
      throw new Error(payload?.message ?? `Resend returned ${response.status}`);
    }
  };
}

const EMAIL = /^[^\s@<>,;"]+@[^\s@<>,;"]+\.[^\s@<>,;"]+$/;

/** The address in what the person gave as contact, when it is one. */
export function replyAddress(contact: string): string | undefined {
  const word = contact.trim().split(/\s+/).find((w) => EMAIL.test(w));
  return word && word.length <= 254 ? word : undefined;
}

/** One line, with nothing a mail header could be broken by. */
const oneLine = (s: string, most: number) => s.replace(/[\r\n\t\u0000-\u001f\u007f]+/g, " ").trim().slice(0, most);

/** A meta value as the mail shows it: short, on one line. */
function shown(v: unknown): string | undefined {
  if (v === null || v === undefined || v === "") return undefined;
  return oneLine(typeof v === "string" ? v : JSON.stringify(v), 300);
}

/** The lines of `meta` the mail shows first, in this order, when they're there. */
const SHOWN: [key: string, label: string][] = [
  ["app", "App"], ["build", "Build"], ["commit", "Commit"], ["macos", "macOS"], ["mac", "Mac"], ["arch", "Arch"],
  ["link", "Link"], ["connected", "Connected"], ["firmware", "Firmware"], ["device", "Device"], ["board", "Board"],
  ["device_reset", "Device's last restart"], ["device_trouble", "Device trouble"], ["start_error", "Couldn't start"],
  ["unclean_exit", "Stopped unexpectedly"], ["crashes", "Crash reports"], ["brain", "Brain"], ["mood", "Mood"],
  ["left_out", "Left out to fit"],
];

/** The mail for a report. */
export function bugMail(report: {
  id: string; note: string; contact: string; meta: Record<string, unknown>; snapshot: Uint8Array; to: string;
}): BugMail {
  const { id, note, contact, meta } = report;
  const first = oneLine(note.split("\n").find((l) => l.trim()) ?? "", 70) || "no words";
  const version = shown(meta.app);
  const lines = [
    note.trim() || "(They wrote nothing.)",
    "",
    `From: ${oneLine(contact, L.BUG_REPORT_CONTACT_CHARS) || "(no contact given)"}`,
    `Report: ${id}`,
    "",
    ...SHOWN.flatMap(([key, label]) => {
      const value = shown(meta[key]);
      return value === undefined ? [] : [`${label}: ${value}`];
    }),
    "",
    `The snapshot is attached (${Math.ceil(report.snapshot.length / 1024)} KB). It is also kept ${L.BUG_REPORTS_KEPT_DAYS} days:`,
    `GET /v1/admin/bug-reports/${id} with the admin token.`,
  ];
  return {
    to: report.to,
    from: BUG_REPORT_FROM,
    replyTo: replyAddress(contact),
    subject: `Boop bug: ${first}${version ? ` (${version})` : ""}`,
    text: lines.join("\n"),
    attachment: { filename: `boop-bug-report-${id.slice(0, 8)}.zip`, content: report.snapshot },
  };
}

/** Whether these bytes start as a zip does. */
export function isZip(bytes: Uint8Array): boolean {
  return bytes.length > 22 && bytes[0] === 0x50 && bytes[1] === 0x4b && bytes[2] === 0x03 && bytes[3] === 0x04;
}
