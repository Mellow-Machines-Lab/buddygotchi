// What the Mac window's page knows of the agents, beside the board it
// runs: the Mac's roster and the board's own state lines. The firmware
// draws every agent itself. This only decides when the agenda sign may show.

// The roster's rows, and the request in front.
export class Desks {
  rows = [];

  apply(rows) {
    this.head = rows.find(r => r.status === 'waiting')?.request;
    this.rows = rows;
  }
}

// Only the Mac knows the actual glyph widths. Keep a joined emoji, a
// character with its marks, or a Hangul syllable intact at a cut.
const graphemes = new Intl.Segmenter(undefined, { granularity: 'grapheme' });

function prefix(text, width, measure) {
  let part = '';
  for (const { segment } of graphemes.segment(text)) {
    if (measure(part + segment) > width) break;
    part += segment;
  }
  return part;
}

export function fit(name, width, measure, suffix = '') {
  if (measure(name + suffix) <= width) return name + suffix;
  const tail = '…' + suffix;
  return prefix(name, width - measure(tail), measure).trimEnd() + tail;
}

export class CrewWindow {
  live = new Desks();
  backlight = 255;
  moments = new Map();
  listening = false;
  listenUntil = 0;
  replyUntil = 0;

  constructor() {
    this.reduced = matchMedia('(prefers-reduced-motion: reduce)');
  }

  reset() {
    this.moments.clear();
    this.previewID = this.attention = null;
    this.listening = false;
    this.listenUntil = this.replyUntil = 0;
  }

  listen(on, waiting = false) {
    const now = performance.now();
    this.listening = on;
    // Behaviour::kListenMs + kReplyWaitMs. The board can still be
    // drawing its mic after release.
    this.listenUntil = on ? now + 38000 : 0;
    this.replyUntil = waiting ? now + 8000 : 0;
  }

  // Each frame: a mic the board never closed stops counting as listening.
  expire(now) {
    if (this.listening && now >= this.listenUntil) this.listen(false);
  }

  state(line) {
    if (!line.includes('"state"') && !line.includes('"do"')) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.t === 'do' && msg.id > 0) {
      // A spoken nudge belongs to the existing knock.
      if (msg.name === 'react' && msg.args?.attn > 0) return;
      if (msg.name === 'listening') return this.listen(true);
      if (msg.name === 'stop_listening') return this.listen(false);
      if (msg.args?.say != null && msg.name !== 'call' && (this.listening || this.replyUntil))
        this.listen(false);
      // A missed ended on a reset must never grow this list indefinitely.
      if (this.moments.size >= 64) this.moments.clear();
      this.moments.set(msg.id, {call: msg.name === 'call', greeting: !!msg.args?.greeting});
      return;
    }
    if (msg.t !== 'state') return;
    this.attention = msg.attn?.id;
    this.presenting = !!(msg.card || msg.show);
    this.suspended = !!msg.list || msg.base === 'asleep' || (!!msg.attn && !msg.attn.id);
    this.quietMotion = !!msg.when?.includes('oncall');
  }

  event(line) {
    if (!line.includes('talk_') && !line.includes('ended')) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.kind === 'ended') this.moments.delete(msg.data?.id);
    if (msg.kind === 'talk_on') this.listen(true);
    if (msg.kind === 'talk_off' && this.listening) this.listen(false, true);
  }

  update(snapshot) {
    this.agendaAllowed = snapshot?.agendaAllowed === true;
    this.agendaVolume = this.agendaAllowed ? snapshot.agendaVolume || 0 : 0;
    this.previewID = snapshot?.previewID;
    this.live.apply(snapshot?.rows ?? []);
  }
}
