import { workPace } from './crew-motion.js';

// What the Mac window's page knows of the agents, beside the board it
// runs: the Mac's roster and the board's own state lines. The firmware
// draws every agent itself. This only decides when the Mac's own sounds
// (desktop keys, work voices) and the agenda sign may play.
const drives = ['happy','proud','focused','cross','sad','lonely','company','playful','tired','tense'];
// Local hints only. Older hosts omit the whole object. Never copy feelings
// or personality to the USB state, the recording bank or a session title.
function readFeelings(input) {
  const result = {};
  for (const key of drives) {
    const n = input?.[key];
    result[key] = Number.isFinite(n) ? Math.min(1, Math.max(0,n)) : 0;
  }
  if (['gentle','cheeky','grumpy','provocative'].includes(input?.temperament))
    result.temperament = input.temperament;
  return result;
}
// Match Feelings.some. Comfort comes before impatience, including on a
// snapshot that arrives before the corresponding face on the board.
export function subduedMood(mood, feelings) {
  if (feelings?.sad >= .5 || mood === 'sad' || mood === 'wounded') return 'sad';
  if (feelings?.cross >= .5 || ['cross','annoyed','grumpy','angry'].includes(mood)) return 'cross';
}

// The roster's rows and the work clock the keys keep time to.
export class Desks {
  rows = [];
  clock = 0;
  pace = 1;
  tick = null;

  workTime(now) { return this.clock + (now - (this.tick ?? now)) * this.pace; }

  apply(rows, now) {
    this.clock = this.workTime(now);
    this.tick = now;
    this.pace = workPace(rows.filter(r => r.status === 'working').length);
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
  stateAt = -Infinity;
  moments = new Map();
  listening = false;
  listenUntil = 0;
  replyUntil = 0;

  constructor() {
    this.reduced = matchMedia('(prefers-reduced-motion: reduce)');
    this.feelings = readFeelings();
  }

  reset() {
    this.feelings = readFeelings();
    this.moments.clear();
    this.previewID = this.attention = null;
    this.listening = false;
    this.listenUntil = this.replyUntil = 0;
    this.stateAt = -Infinity;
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
    this.stateAt = performance.now();
    // A live work picture (pic) can stay up the whole turn. It should
    // still sound like work. A result or an agent's show has the floor.
    const working = msg.base === 'working' && msg.busy > 0 && !msg.attn && !msg.card && !msg.show;
    this.workVolume = working && Number.isFinite(msg.vol) ? Math.max(0, Math.min(msg.vol, 10)) : 0;
    this.attention = msg.attn?.id;
    this.presenting = !!(msg.card || msg.show);
    this.boardAct = msg.act === 'tool_use' || !msg.act ? msg.base : msg.act;
    this.mood = msg.mood;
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
    this.feelings = readFeelings(snapshot?.feelings);
    this.agendaAllowed = snapshot?.agendaAllowed === true;
    this.agendaVolume = this.agendaAllowed ? snapshot.agendaVolume || 0 : 0;
    this.workSoundsAllowed = snapshot?.workSoundsAllowed === true;
    // False while Boop's own live speech says the work lines.
    this.workVoices = snapshot?.workVoices !== false;
    this.watched = snapshot?.watched;
    this.previewID = snapshot?.previewID;
    this.live.apply(snapshot?.rows ?? [], performance.now());
  }

  // The front agent, while it works and the board shows its work: the
  // one desk the keys and the work voices follow.
  soundingDesks(now) {
    if (!this.workSoundsAllowed || !this.workVolume || this.faceDown || !this.backlight ||
        now - this.stateAt >= 22000 || this.suspended || this.quietMotion || this.listening ||
        this.attention || this.live.head || this.previewID) return [];
    // A work-stream call is routine activity, often several per second.
    // An actual voice or effect still takes the shared speaker first.
    for (const m of this.moments.values()) if (!m.call) return [];
    const row = this.live.rows.find(r => r.id === this.watched && r.status === 'working');
    return row ? [{ ...row, act: this.boardAct }] : [];
  }
}
