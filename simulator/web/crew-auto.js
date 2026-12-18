// Presentation only. A close-up borrows a desk's pose and clock. It never
// selects a thread, queues a Moment, moves a seat or starts a sound.
import { climbAt, reminders, winMs } from './crew-motion.js';

export const zoomMs = 190;
const odds = { thanks: .60, work: .20, break: .10 };
const durations = { approve: 3600, question: 3000, plan: 3000, thanks: 1700, work: 2300, break: 2300, failed: 2500 };
const breakDelay = 2200;

export class AutoView {
  constructor(random = Math.random) {
    this.random = random;
    this.seen = new WeakSet();
    this.nextResult = this.nextSurprise = this.resume = 0;
  }

  interrupt(now) {
    this.active = null;
    this.breakFor = null;
    this.resume = now + 1500;
  }

  // Called even when blocked. A late title, leaving Focus, returning to
  // the screen or changing preferences must never replay a missed event.
  frame(desks, now, { enabled, head, headSince, moment, owner, voices, rehearsal, presenting }) {
    const rows = desks.rows;
    const waiting = head && rows.find(r => r.status === 'waiting' && r.request === head);
    const front = waiting && waiting.request !== this.head;
    if (this.head !== head) {
      this.head = waiting?.request;
      this.checkedIn = this.climbed = false;
    }
    const result = rows.filter(r => r.result && !this.seen.has(r.result));
    for (const row of result) this.seen.add(row.result);
    const thanks = moment?.status === 'working' && owner?.status === 'working' && !this.seen.has(moment);
    if (thanks) this.seen.add(moment);
    const voice = voices?.find(v => !this.seen.has(v));
    if (voice) for (const v of voices) this.seen.add(v);

    const blocked = !enabled || desks.pinned != null || rows.length < 2;
    const page = desks.page;
    const active = this.active;
    if (active) {
      const row = page.find(r => r.id === active.id);
      if (blocked || now >= active.until || row?.status !== active.status ||
          row?.request !== active.request || row?.result !== active.result ||
          (presenting && (active.status === 'working' || active.kind === 'break')) ||
          (active.status === 'waiting' ? waiting !== row : head || desks.head) ||
          (active.reminder && (!Number.isFinite(row.checkInAt) || row.kind !== active.requestKind)) ||
          (active.moment && active.moment !== moment)) this.active = null;
    }
    // Keep the camera on the board's clock. A request may have spent
    // minutes behind another desk before its first knock. Consume missed
    // opportunities even when Focus, a gesture or Reduce Motion blocks us.
    let revisit;
    if (waiting && Number.isFinite(waiting.checkInAt)) {
      if (!this.checkedIn && now >= waiting.checkInAt) {
        this.checkedIn = true;
        if (now - waiting.checkInAt < 750) revisit = 'check-in';
      }
      const climb = headSince + climbAt;
      if (!this.climbed && now >= climb) {
        this.climbed = true;
        if (waiting.kind === 'approve' && now - climb < 750) revisit = 'climb';
      }
    }
    // Give Fleet time to settle between a win and a possible break.
    // Only the desk that celebrated gets a chance, once.
    const rest = this.breakFor && rows.find(r => r.result === this.breakFor && now >= r.since + winMs(r) + breakDelay);
    if (rest) this.breakFor = null;
    if (blocked) return null;

    const start = (row, kind, until, tied) => {
      if (!row || !page.includes(row)) return;
      this.active = { id: row.id, kind, status: row.status, request: row.request,
        result: row.result, at: now, until: until ?? now + durations[kind], moment: tied };
    };
    if (head || desks.head) {
      if (front && page.includes(waiting)) {
        start(waiting, Object.hasOwn(durations, waiting.kind) ? waiting.kind : 'approve');
      } else if (revisit && page.includes(waiting) && !this.active && now >= this.resume) {
        const until = revisit === 'climb'
          ? headSince + climbAt + reminders.approve.count * reminders.approve.period
          : waiting.checkInAt + 3600;
        start(waiting, revisit, until);
        this.active.reminder = true;
        this.active.requestKind = waiting.kind;
      }
      return this.active;
    }
    if (now < this.resume) return null;

    // Collapse a burst. Prefer the real board's subject when available.
    // Never give a chat nod, a stopped turn or a stale snapshot a win.
    const fresh = result.filter(r => page.includes(r) && now - r.since < 1000);
    const row = fresh.find(r => r === owner) ?? fresh.find(r => r.status === 'failed') ?? fresh[0];
    if (row && now >= this.nextResult) {
      start(row, row.status, row.since + (row.status === 'done' ? winMs(row) : durations.failed));
      this.breakFor = row.status === 'done' ? row.result : null;
      this.nextResult = now + 4000;
      this.nextSurprise = Math.max(this.nextSurprise, this.nextResult);
    } else if (!this.active && !presenting && thanks && this.random() < odds.thanks) {
      start(owner, 'thanks', undefined, moment);
    } else if (!this.active && !presenting && (!moment || moment.call) && (rehearsal || now >= this.nextSurprise)) {
      const speaker = page.find(r => r.id === voice?.id && r.status === 'working');
      const kind = speaker ? 'work' : 'break';
      const freshBreak = rest && page.includes(rest) && now - rest.since - winMs(rest) - breakDelay < 750;
      if ((speaker || freshBreak) && (rehearsal || this.random() < odds[kind])) {
        start(speaker ?? rest, kind);
        this.nextSurprise = now + 45000 + this.random() * 45000;
      }
    }
    return this.active;
  }
}

// A separate, silent rehearsal. Use real desk transitions and the usual
// camera, with the dice fixed for the speaking worker and the break.
export function rehearse(demo, elapsed, examples, now) {
  if (demo.count === -2) {
    const phase = elapsed < 1500 ? 0 : elapsed < 29500 ? 1 : 2;
    if (demo.phase === phase) return;
    demo.phase = phase;
    const rows = examples(4, 0);
    if (phase === 1) Object.assign(rows[1], {
      status:'waiting', request:1, kind:'approve', checkInAt:now + 8000
    });
    demo.desks.apply(rows, now, now);
    return;
  }
  const phase = [2000, 6000, 10000, 10800, 13300, 14000, 18000, 19000, 23400, 24000]
    .filter(t => elapsed >= t).length;
  if (demo.phase === phase) return;
  demo.phase = phase;
  const rows = examples(4, 0), [a,b,c,d] = rows;
  if (elapsed >= 2000 && elapsed < 10000) a.status = 'done';
  if (elapsed >= 6000 && elapsed < 10000) Object.assign(b, {status:'waiting', request:1, kind:'approve'});
  if (elapsed >= 14000 && elapsed < 18000) Object.assign(c, {status:'waiting', request:2, kind:'question'});
  if (elapsed >= 19000) d.status = 'failed';
  if (elapsed >= 23400) b.status = 'done';
  if (elapsed >= 24000) c.status = 'done';
  demo.voice = elapsed >= 10800 && elapsed < 13300 ? [{id: c.id}] : [];
  demo.desks.apply(rows, now);
}
