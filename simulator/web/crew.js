import { acts, cell, frameAt, pose, rests, tiers, touches, winMs, wins, workPace } from './crew-motion.js';
import { AutoView, rehearse, zoomMs } from './crew-auto.js';

// Multi-thread trial for the Mac's floating window. One firmware board still
// drives the sound and the ordinary view. Neither the previews nor a layout
// change can send a hook, play a second alert or answer an agent.
const pageSize = 9;
const finished = row => ['done', 'failed', 'stopped'].includes(row.status);
// MomentOutput.replyMoves are turn endings, even without a clickable name.
const turnReplies = new Set(['nod', 'nod-full', 'nod-relieved', 'tilt', 'wince']);
export const colors = { working: '#ffffff', waiting: '#ffda38', done: '#a5c7b1', failed: '#ff886f', stopped: '#c1bdd1' };
export const restPlate = '#29332f';
const actions = { working: 'Working', waiting: 'Needs you', done: 'Done', failed: 'Failed', stopped: 'Stopped' };
const kinds = { plan: 'Review plan', approve: 'Needs approval', question: 'Question' };
const activities = {
  tool_use: 'Typing', analyzing: 'Reading', terminal: 'Running', waiting: 'Waiting on a tool',
  chat_lean: 'Chatting', chat_wondering: 'Thinking', chat_waiting: 'Thinking', chat_bored: 'Still thinking',
};
const restNames = { tea: 'Tea break', stretch: 'Stretch', 'look-around': 'Daydreaming', melt: 'Phew', 'idle-proud': 'Proud' };
const previews = [
  ['Checkout', 'Store · Competitor checkout and cross-border research'],
  ['Shipping', 'Store · Shipping costs for cross-border orders'],
  ['Motion', 'Boop · Idle and typing animations'],
  ['云仓成本', '商店 · 云仓成本与跨境配送方案对比'],
  ['Sound', 'Boop · Sound design for completed tasks'],
  ['Search', 'Store · Search traffic and landing pages'],
  ['翻訳', 'Boop · 日本語の表示と翻訳チェック'],
  ['Pricing', 'Store · Pricing tests for repeat buyers'],
  ['결제', 'Store · 한국어 결제 화면 검토'],
];

export class Desks {
  rows = [];
  focus = null;
  // A pin belongs to a session, never to its current position on a page.
  pinned = null;
  multi = false;
  // Deal a new finish per actual turn. Sorting, paging and Focus never
  // deal again. Preview and live each have their own sequence.
  successes = 0;
  clock = 0;
  pace = 1;
  tick = null;

  workTime(now) { return this.clock + (now - (this.tick ?? now)) * this.pace; }

  apply(rows, now, wall = Date.now()) {
    this.clock = this.workTime(now);
    this.tick = now;
    this.pace = workPace(rows.filter(r => r.status === 'working').length);
    this.head = rows.find(r => r.status === 'waiting')?.request;
    // Keep every surviving seat in place. Only fill vacancies and close
    // holes at the end. A request arriving never sorts a desk to the front.
    const old = new Map(this.rows.map((row, i) => [row.id, { row, i }]));
    const ids = new Set(rows.map(r => r.id));
    const seats = Array(rows.length).fill(null), incoming = [];
    let firstNew;
    for (const r of rows) {
      const former = old.get(r.id), was = former?.row;
      const unchanged = was && was.status === r.status && was.request === r.request &&
        was.finishedAt === r.finishedAt && was.requestedAt === r.requestedAt;
      // Convert the Mac's event time to this page's clock just once. A
      // delayed snapshot mustn't restart a win or erase time spent waiting.
      const at = r.status === 'waiting' ? r.requestedAt : r.finishedAt;
      const elapsed = Number.isFinite(at) ? Math.max(0, wall - at) : 0;
      const row = { ...r, since: unchanged ? was.since : now - elapsed };
      // The Mac sets the reminder deadline only for the front request.
      if (Number.isFinite(r.checkInAt)) row.checkInAt = now + (r.checkInAt - wall);
      if (unchanged && was.pet) row.pet = was.pet;
      // Track actual work through a rename, an input request and a late
      // roster refresh. Chat replies have their own small nod or tilt.
      if (unchanged && was.result) {
        row.result = was.result;
      } else if (!unchanged && (r.status === 'done' || r.status === 'failed') &&
                 (was?.status === 'working' || was?.status === 'waiting') &&
                 was.workKind !== 'chat' && !was.act?.startsWith('chat_')) {
        row.result = {};
      }
      if (r.status === 'waiting' && !unchanged) firstNew ??= r.id;
      if (r.status === 'done') {
        const turn = unchanged ? was.turn : this.successes++;
        Object.assign(row, { turn, win: turn % wins.length, rest: rests[turn % rests.length] });
      }
      if (former && former.i < rows.length) seats[former.i] = row;
      else incoming.push(row);
    }
    let at = 0;
    this.rows = seats.map(r => r ?? incoming[at++]);
    const previous = old.get(this.focus)?.row;
    const wasWaiting = previous?.status === 'waiting';
    const waits = rows.filter(r => r.status === 'waiting');
    const resolved = wasWaiting && !waits.some(r => r.id === this.focus);
    if (rows.length < 2 || !ids.has(this.pinned)) this.pinned = null;
    if (this.pinned != null) this.focus = this.pinned;
    else if (firstNew && !wasWaiting || resolved || !ids.has(this.focus))
      this.focus = waits[0]?.id ?? rows[0]?.id ?? null;
    this.multi = rows.length > 1 || (this.multi && rows.length === 1 && finished(rows[0]));
  }

  get index() { return this.rows.findIndex(r => r.id === this.focus); }
  get start() { return Math.floor(Math.max(0, this.index) / pageSize) * pageSize; }
  get page() { return this.rows.slice(this.start, this.start + pageSize); }
  get visibleRows() { return this.pinned == null ? this.page : [this.rows[this.index]]; }
  get otherRequest() { return this.requestAfter(this.focus); }
  requestAfter(id) {
    const start = this.rows.findIndex(row => row.id === id);
    for (let i = 1; i < this.rows.length; i++) {
      const r = this.rows[(start + i) % this.rows.length];
      if (r.status === 'waiting') return r;
    }
  }
  step(by) {
    const n = this.rows.length;
    if (n) this.focus = this.rows[(this.index + by + n) % n].id;
    if (this.pinned != null) this.pinned = this.focus;
  }
  nextPage(by) {
    const pages = Math.ceil(this.rows.length / pageSize);
    if (pages > 1) this.focus = this.rows[((this.start / pageSize + by + pages) % pages) * pageSize].id;
  }
}

export function layout(n) {
  const cols = n <= 2 ? n : n <= 4 ? 2 : 3, rows = Math.ceil(n / cols);
  const w = (478 - 12 * (cols - 1)) / cols, h = n === 2 ? 178 : (262 - 12 * (rows - 1)) / rows;
  return Array.from({ length: n }, (_, i) => {
    const row = Math.floor(i / cols), len = Math.min(cols, n - row * cols);
    return { x: 12 + ((cols - len) / 2 + i % cols) * (w + 12), y: (n === 2 ? 86 : 44) + row * (h + 12), w, h };
  });
}

// A break belongs to the same result. It can never trigger a new alert.
export function deskPhase(row, now, reduced) {
  if (row.status !== 'done') return row.status;
  return reduced || now - row.since >= winMs(row) ? 'break' : 'celebrate';
}

export function waitingLabel(row, now) {
  const seconds = Math.max(0, Math.floor((now - row.since) / 1000));
  const kind = kinds[row.kind] ?? actions.waiting;
  if (seconds < 5) return kind;
  return kind + ' · ' + (seconds < 60 ? seconds + 's' : Math.floor(seconds / 60) + 'm');
}

// A local rehearsal with no real row IDs or interactions with the link.
export function examples(n, elapsed) {
  // Show each opening in turn by choosing five or nine desks. The
  // second request stays quiet, just as it would behind a live one.
  const first = n === 9 ? 'approve' : 'question';
  const second = n === 9 ? 'question' : 'approve';
  return previews.slice(0, n).map(([shortName, title], i) => {
    let status = 'working';
    if (elapsed >= 850 && i === 1 || elapsed >= 1750 && i === 3) status = 'waiting';
    if (elapsed >= 3500 && i === 0 || elapsed >= 4100 && i === 4) status = 'done';
    if (elapsed >= 5000 && i === 7) status = 'failed';
    if (elapsed >= 8200 && i === 6) status = 'waiting';
    if (elapsed >= 9600 && i === 2 || elapsed >= 12000 && i === 5 || elapsed >= 14500 && i === 8) status = 'done';
    if (elapsed >= 16800 && i === 3) status = 'working';
    return { id: -(i + 1), act: acts[i % acts.length], shortName, title, status, client: i % 2 ? 'claude' : 'codex',
      kind: i === 1 ? first : i === 3 ? second : 'plan', request: status === 'waiting' ? i + 1 : 0 };
  });
}

function inside(x, y, r) {
  return x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;
}

// Keep the caption a quiet selection target, even on the nine-desk page.
const labelHeight = desks => (desks.pinned != null ? 27 : desks.page.length <= 2 ? 25 : 22) + 6;

// Only the Mac knows the actual glyph widths. Keep a joined emoji, a
// character with its marks, or a Hangul syllable intact at a line break.
const graphemes = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
const words = new Intl.Segmenter(undefined, { granularity: 'word' });
const font = size => '600 ' + size + 'px -apple-system, system-ui, sans-serif';

function prefix(text, width, measure) {
  let part = '';
  for (const { segment } of graphemes.segment(text)) {
    if (measure(part + segment) > width) break;
    part += segment;
  }
  return part;
}

function fit(name, width, measure, suffix = '') {
  if (measure(name + suffix) <= width) return name + suffix;
  const tail = '…' + suffix;
  return prefix(name, width - measure(tail), measure).trimEnd() + tail;
}

export function titleLines(title, width, measure) {
  if (measure(title) <= width) return [title];
  let first = prefix(title, width, measure);
  // Prefer a whole word unless that would leave most of the first line
  // empty, e.g. a short project name followed by unspaced CJK text.
  const space = first.lastIndexOf(' ');
  if (title[first.length] !== ' ' && space >= first.length / 2) first = first.slice(0, space);
  // A long unspaced title can leave a single character below a full
  // line. Balance the two lines without splitting a composed character.
  if (/^[\p{Script=Han}\p{Script=Hangul}\p{Script=Katakana}\p{Script=Hiragana}]$/u.test(title.slice(first.length))) {
    const middle = measure(title) / 2, limit = first.length;
    let best = Math.abs(measure(first) - middle);
    for (const {index} of words.segment(title)) {
      if (index <= space + 1 || index >= limit) continue;
      const gap = Math.abs(measure(title.slice(0, index)) - middle);
      if (gap < best && measure(title.slice(index)) <= width) {
        first = title.slice(0, index);
        best = gap;
      }
    }
  }
  return [first.trimEnd(), fit(title.slice(first.length).trimStart(), width, measure)];
}

// Swift already assigns short names by session. Two different names can
// still look identical after clipping. Resolve that tie by row ID, never
// by who is selected, which desk is waiting, or the order of the snapshot.
export function captions(page, width, measure) {
  const labels = new Map(), used = new Set();
  for (const row of [...page].sort((a, b) => a.id - b.id)) {
    const name = row.shortName || row.title || row.client;
    const suffix = name.match(/[\s·-]*\d{1,4}$/u)?.[0] ?? '';
    let label = fit(name.slice(0, name.length - suffix.length), width, measure, suffix);
    for (let n = 2; used.has(label.normalize().toLowerCase()); n++)
      label = fit(name, width, measure, ' ' + n);
    labels.set(row.id, label);
    used.add(label.normalize().toLowerCase());
  }
  return labels;
}

// The props are in the pose's own 220 × 134 space. One still frame of
// the firmware supplies the resting face. Only the steam keeps moving.
function oval(g, x, y, rx, ry, color) {
  g.fillStyle = color;
  g.beginPath(); g.ellipse(x, y, rx, ry, 0, 0, Math.PI * 2); g.fill();
}

function paw(g, x, y) {
  const blue = g.createRadialGradient(x - 2, y - 3, 1, x, y, 9);
  blue.addColorStop(0, '#91d5ff'); blue.addColorStop(.7, '#4b9ee6'); blue.addColorStop(1, '#225b96');
  oval(g, x, y, 9, 9, blue);
  oval(g, x - 2, y - 3, 2.5, 2, '#d1ecff');
}

function tea(g, time) {
  g.translate(151, 93);
  g.strokeStyle = '#a3bdb5'; g.lineWidth = 4; g.lineCap = 'round';
  for (const x of [9, 25]) {
    const curl = 3.5 * Math.sin(time * .003 + x);
    g.beginPath(); g.moveTo(x, -10);
    g.bezierCurveTo(x - 12 + curl, -18, x + 10 + curl, -23, x, -33); g.stroke();
  }
  oval(g, 18, 36, 34, 5, '#416c59');
  oval(g, 18, 34, 34, 4, '#8eb59c');
  g.strokeStyle = '#83b399'; g.lineWidth = 7;
  g.beginPath(); g.ellipse(42, 13, 12, 10, 0, 0, Math.PI * 2); g.stroke();
  const glaze = g.createLinearGradient(-5, 0, 40, 0);
  glaze.addColorStop(0, '#39735b'); glaze.addColorStop(.48, '#b5dfc3'); glaze.addColorStop(1, '#76ae90');
  g.fillStyle = glaze;
  g.beginPath(); g.moveTo(-5, 0); g.lineTo(42, 0);
  g.quadraticCurveTo(42, 34, 21, 34); g.lineTo(15, 34);
  g.quadraticCurveTo(-5, 34, -5, 0); g.fill();
  oval(g, 18.5, 0, 23.5, 5, '#dcffea');
  oval(g, 18.5, 1, 19, 3, '#754328');
  paw(g, -5, 14);
}

function doneSign(g, age) {
  const rise = Math.max(0, 1 - age / 320);
  g.translate(110, 110 + 13 * rise * rise);
  g.globalAlpha = 1 - rise;
  g.rotate(-.025);
  g.fillStyle = '#88d8a2';
  g.beginPath(); g.roundRect(-74, -16, 148, 38, 10); g.fill();
  g.textAlign = 'center'; g.textBaseline = 'middle';
  g.fillStyle = '#0b2b1c'; g.font = font(31);
  g.fillText('✓ DONE', 0, 4, 115);
  paw(g, -67, -14); paw(g, 67, -14);
}

function requestBubble(g, x, y, side, kind) {
  g.save();
  g.translate(x, y); g.scale(side / 32, side / 32);
  g.fillStyle = colors.waiting;
  g.beginPath(); g.roundRect(-16, 0, 32, 28, 8); g.fill();
  g.beginPath(); g.moveTo(-9, 25); g.lineTo(-13, 35); g.lineTo(3, 25); g.fill();
  // The same three marks as gel/props.cpp. These are labels, never
  // yes/no controls. The action always happens in the original session.
  g.fillStyle = g.strokeStyle = '#2b2105';
  g.lineCap = 'round'; g.lineJoin = 'round'; g.lineWidth = 3;
  if (kind === 'plan') {
    g.beginPath(); g.roundRect(-8, 4, 16, 20, 2); g.fill();
    g.fillStyle = colors.waiting;
    for (let i = 0; i < 3; i++) g.fillRect(-5, 8 + 5 * i, i === 2 ? 6 : 10, 2);
  } else if (kind === 'approve') {
    g.beginPath(); g.moveTo(-12, 14); g.lineTo(-8, 19); g.lineTo(-2, 9);
    g.moveTo(3, 10); g.lineTo(11, 18); g.moveTo(3, 18); g.lineTo(11, 10); g.stroke();
  } else {
    g.font = 'bold 26px -apple-system, sans-serif';
    g.textAlign = 'center'; g.textBaseline = 'middle';
    g.fillText(kind === 'question' ? '?' : '!', 0, 15);
  }
  g.restore();
}

export class CrewWindow {
  live = new Desks();
  auto = new AutoView();
  automatic = true;
  demo = null;
  visible = false;
  enabled = true;
  backlight = 255;
  stateAt = -Infinity;
  lastReport = '';
  moments = new Map();

  constructor(ctx, say) {
    this.ctx = ctx;
    this.say = say;
    this.reduced = matchMedia('(prefers-reduced-motion: reduce)');
    this.art = new Image();
    this.art.onerror = () => say({ log: 'Thread artwork unavailable. Using single view.' });
    this.art.src = './crew.png';
    // Character pack levels, including all Cross and Lonely faces.
    // Keep drawing the previous face while the next decodes.
    fetch('./crew-faces.json').then(r => r.json()).then(faces => {
      this.faces = new Set(faces);
      this.loadFace();
    }).catch(() => say({log: 'Thread faces unavailable. Using single view.'}));
    this.stage = document.createElement('canvas');
    this.stage.width = 502;
    this.stage.height = 328;
    this.surface = this.stage.getContext('2d');
  }

  loadFace() {
    if (!this.faces) return;
    const face = this.faces.has(this.mood) ? this.mood : 'calm';
    if (face === this.loading) return;
    this.loading = face;
    const image = new Image();
    image.onload = () => {
      if (this.loading === face) this.workArt = image;
    };
    image.onerror = () => {
      this.say({log: 'Thread face unavailable. Using single view.'});
      if (this.loading === face) this.workArt = null;
    };
    image.src = './crew-' + face + '.png';
  }

  reset() {
    this.down = this.pokeSound = null;
    this.spot = this.zoom = this.demo = this.reportedView = null;
    this.auto = new AutoView();
    this.moments.clear();
    this.previewID = this.attention = this.listening = null;
    this.streamUntil = 0;
    this.stateAt = -Infinity;
  }

  // Use the current firmware frame for exactly one desk. A Moment with
  // a subject must match its numeric row, even with identical titles.
  liveDesk() {
    const rows = this.live.rows;
    if (this.attention) return rows.find(r => r.status === 'waiting' && r.request === this.attention);
    if (rows.some(r => r.status === 'waiting') || this.covered) return;
    const moment = this.moments?.values().next().value;
    // A spoken finish can omit who, and an acknowledgement has no
    // clickable subject. Both still need this exact Moment's owner.
    if (moment?.targeted || moment?.status) {
      const id = this.owners?.[moment.id];
      return rows.find(r => r.id === id && (moment.status ? r.status === moment.status : finished(r)));
    }
    if (moment?.reply) return;
    // The work stream combines lanes. Its word can outlive the command
    // that sent it (Stream::kCallMs), and has no session on the wire.
    if (this.workAct || moment?.call || performance.now() < this.streamUntil) return;
    return rows.find(r => r.id === this.watched && r.status === 'working' &&
      (moment || (r.act === 'tool_use' ? 'working' : r.act) === this.boardAct));
  }

  // A single board and its real alert clock, cropped above the strip. Its
  // banner is replaced by the named desk and request mark. Background
  // desks use captured poses. The Mac adds soft keys on the shared speaker.
  paintLive(g, frame, waiting) {
    this.surface.putImageData(frame, 0, 0);
    const top = waiting ? 92 : 4;
    const scale = 134 / 324;
    g.drawImage(this.stage, 0, top, 502, 328 - top,
      (220 - 502 * scale) / 2, (top - 4) * scale, 502 * scale, (328 - top) * scale);
  }

  get desks() { return this.demo?.desks ?? this.live; }
  light() {
    const brightness = this.demo && this.visible ? 255 : this.backlight;
    this.ctx.canvas.style.filter = brightness < 255 ? 'brightness(' + brightness / 255 + ')' : '';
  }

  state(line) {
    if (!line.includes('"state"') && !line.includes('"do"')) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.t === 'do' && msg.id > 0) {
      // A spoken nudge belongs to the existing knock. Its delayed ended
      // must never cover the next turn's animation after the person replies.
      if (msg.name === 'react' && msg.args?.attn > 0) return;
      // Keep the link's order through queued, cut and skipped reactions.
      // A missed ended on a reset must never grow this list indefinitely.
      if (this.moments.size >= 64) this.moments.clear();
      const outcome = msg.args?.outcome;
      const status = msg.name === 'task_complete' ?
        (outcome === 'success' ? 'done' : outcome === 'failure' ? 'failed' : 'stopped') :
        /^ack-/.test(msg.args?.clip) ? 'working' : null;
      const targeted = !!msg.args?.who || (msg.name === 'react' && turnReplies.has(msg.args?.reply));
      this.moments.set(msg.id, {id: msg.id, targeted, reply: msg.name === 'reply_ready',
        call: msg.name === 'call', status});
      return;
    }
    if (msg.t !== 'state') return;
    this.stateAt = performance.now();
    // A live work picture (pic) can stay up the whole turn. It should
    // still sound like work. A result or an agent's show has the floor.
    this.workVolume = msg.base === 'working' && msg.busy > 0 && !msg.attn && !msg.card && !msg.show && Number.isFinite(msg.vol)
      ? Math.max(0, Math.min(msg.vol, 10)) : 0;
    // Match the firmware's knock clock. Project metadata may arrive late.
    if (this.attention !== msg.attn?.id ||
        (!msg.attn?.id && (this.agent !== msg.attn?.agent || this.project !== msg.attn?.project)))
      this.headSince = this.stateAt;
    this.attention = msg.attn?.id;
    this.agent = msg.attn?.agent;
    this.project = msg.attn?.project;
    this.workAct = !!msg.wact;
    this.presenting = !!(msg.card || msg.show);
    this.covered = this.presenting || !!msg.pic;
    this.boardAct = msg.act === 'tool_use' || !msg.act ? msg.base : msg.act;
    this.tier = tiers.find(t => msg.when?.includes(t));
    this.mood = msg.mood;
    this.loadFace();
    this.suspended = !!msg.list || msg.base === 'asleep' || (!!msg.attn && !msg.attn.id);
    // Never cover an actual result card, show or request with a solo break.
    this.canRestAlone = msg.base === 'idle' && !msg.busy && !msg.attn && !msg.card && !msg.show && !msg.pic;
    this.quietMotion = !!msg.when?.includes('oncall');
    if (msg.attn) this.demo = null;
  }

  event(line) {
    if (!line.includes('talk_') && !line.includes('ended')) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.kind === 'ended') {
      if (this.moments?.get(msg.data?.id)?.call) this.streamUntil = performance.now() + 2500;
      this.moments?.delete(msg.data?.id);
    }
    if (msg.kind === 'talk_on') this.listening = true;
    if (msg.kind === 'talk_off') this.listening = false;
  }

  update(snapshot, enabled, now, automatic = this.automatic) {
    this.enabled = enabled;
    this.automatic = automatic;
    this.workSoundsAllowed = snapshot?.workSoundsAllowed === true;
    this.owners = snapshot?.owners;
    this.watched = snapshot?.watched;
    this.previewID = snapshot?.previewID;
    this.live.apply(snapshot?.rows ?? [], performance.now(), now);
    if (!enabled) this.live.pinned = null;
    if (!enabled) this.down = this.pokeSound = null;
    if (!enabled || snapshot?.waiting || this.live.head) this.demo = null;
  }

  // An ordinary single desk has no overlay. When Fleet is switched off
  // follow the board's one activity, never the other, hidden desks.
  soundingDesks(now) {
    if (!this.workSoundsAllowed || !this.workVolume || this.faceDown || !this.backlight ||
        now - this.stateAt >= 22000 || this.suspended || this.quietMotion || this.listening ||
        this.demo || this.attention || this.live.head || this.previewID) return [];
    // A work-stream call is routine activity, often several per second.
    // An actual voice or effect still takes the shared speaker first.
    for (const m of this.moments.values()) if (!m.call) return [];
    if (this.enabled) return this.live.visibleRows;
    const row = this.live.rows.find(r => r.id === this.watched && r.status === 'working');
    return row ? [{ ...row, act: this.boardAct }] : [];
  }

  preview(count) {
    this.down = this.pokeSound = this.spot = this.zoom = null;
    this.demo = [-2, -1, 1, 5, 9].includes(count) && this.enabled && !this.attention && !this.live.head
      ? { count, desks: new Desks(), start: performance.now(), phase: -1,
          auto: count < 0 ? new AutoView(() => 0) : null } : null;
  }

  view(mode) {
    const d = this.desks;
    if (mode === 'focus') {
      if (!this.visible || d.pinned != null || d.rows.length < 2) return;
      if (this.spot) {
        if (!d.page.some(row => row.id === this.spot.id)) return;
        d.focus = this.spot.id;
      }
      this.toggleZoom();
    } else if (mode === 'auto' || mode === 'fleet') {
      this.automatic = mode === 'auto';
      if (this.demo?.auto) this.preview(0);
      if (this.desks.pinned != null) this.toggleZoom();
      this.live.pinned = null;
      this.auto?.interrupt(performance.now());
      this.spot = null;
    }
  }

  draw(frame) {
    const now = performance.now();
    if (this.demo) {
      const elapsed = now - this.demo.start;
      const phase = [850, 1750, 3500, 4100, 5000, 8200, 9600, 12000, 14500, 16800].filter(t => elapsed >= t).length;
      if (elapsed >= 30000) this.demo = null;
      else if (this.demo.auto) rehearse(this.demo, elapsed, examples, now);
      else if (this.demo.phase !== phase) {
        this.demo.phase = phase;
        this.demo.desks.apply(examples(this.demo.count, elapsed), now);
      }
    }
    const desks = this.desks;
    const reduced = this.reduced.matches || this.quietMotion;
    // A menu preview borrows the whole board only for its own command.
    // The roster and the link may arrive in either order. A queued
    // preview waits its turn, and an ended one cannot hide Fleet again.
    const preview = !reduced && !this.attention && !this.live.head && this.previewID > 0 &&
      this.moments.keys().next().value === this.previewID;
    const soloDone = desks.rows.length === 1 && desks.rows[0].status === 'done';
    const live = !this.suspended && now - this.stateAt < 22000 && (soloDone ? this.canRestAlone : desks.multi);
    const shown = this.enabled && !this.listening && this.art.naturalWidth > 0 && this.workArt?.naturalWidth > 0 &&
      !preview && (this.demo || live);
    if (this.visible !== !!shown) { this.visible = !!shown; this.light(); }
    const pinned = desks.pinned != null, canFocus = !!shown && desks.rows.length > 1;
    if (this.reportedView?.focus !== pinned || this.reportedView?.canFocus !== canFocus) {
      this.reportedView = {focus: pinned, canFocus};
      this.say(this.reportedView);
    }
    const liveRow = frame && !this.demo && !reduced ? this.liveDesk() : null;
    const motion = shown && !reduced && !this.faceDown && !this.zoom &&
      (!this.down || (this.spot != null && this.down.shot === this.spot));
    const moment = this.moments.values().next().value;
    // Consume events even behind a preview or a manual pin. Reveal a
    // request only when the roster and the board agree on its identity.
    const active = this.auto?.frame(this.live, now, {
      enabled: !!(this.automatic && motion && !this.demo && this.backlight && !this.previewID),
      // A result card can arrive with the very turn that earned the win.
      // Use that desk's recorded pose while the board shows its card.
      head: this.attention, headSince: this.headSince, moment, owner: liveRow,
      voices: this.voices?.playing, presenting: this.presenting
    });
    const shot = this.demo ? this.demo.auto?.frame(desks, now, {
      enabled: motion, head: desks.head, headSince: desks.rows.find(r => r.status === 'waiting')?.since,
      voices: this.demo.voice, rehearsal: true
    }) : active;
    this.spot = shot ?? null;
    if (!this.visible) {
      this.pokeSound = this.down = this.zoom = null;
      this.lastReport = '';
      return false;
    }
    const page = desks.visibleRows, start = desks.start;
    const selected = page.find(r => r.id === shot?.id) ?? desks.rows[desks.index];
    const fleet = !pinned && desks.rows.length > 1;
    const boxes = layout(page.length), g = this.ctx;
    const clock = desks.workTime(now);
    const count = status => desks.rows.filter(r => r.status === status).length;
    const working = count('working'), waiting = count('waiting'), done = count('done');
    const breaks = page.filter(row => deskPhase(row, now, reduced) === 'break').length;
    const report = (this.demo ? 'preview' : 'live') + ' total=' + desks.rows.length + ' working=' + working +
      ' waiting=' + waiting + ' done=' + done + ' failed=' + count('failed') + ' stopped=' + count('stopped') +
      ' tea=' + breaks + (pinned ? ' focus=' + (this.demo ? desks.pinned : 'on') : '') +
      (shot ? ' spot=' + shot.kind : '');
    g.save();
    g.clearRect(0, 0, 502, 410);
    g.beginPath(); g.roundRect(0, 0, 502, 410, 110); g.clip();
    g.fillStyle = '#000'; g.fillRect(0, 0, 502, 410);
    const text = (s, x, y, size, color, max = 475) => {
      g.fillStyle = color; g.textAlign = 'center'; g.textBaseline = 'middle';
      g.font = font(size);
      g.fillText(s, x, y, max);
    };
    const pill = (x, y, w, h, c) => {
      g.fillStyle = c; g.beginPath(); g.roundRect(x, y, w, h, h / 2); g.fill();
    };
    const parts = [[working, 'working', colors.working], [waiting, waiting === 1 ? 'needs you' : 'need you', colors.waiting],
      [done, 'done', colors.done], [count('failed'), 'failed', colors.failed], [count('stopped'), 'stopped', colors.stopped]]
      .filter(p => p[0]);
    const paged = desks.rows.length > pageSize;
    this.waitHit = null;
    if (pinned) {
      const others = waiting - Number(selected.status === 'waiting');
      const label = others ? (others === 1 ? '1 other needs you' : others + ' others need you') + ' ›' :
        this.demo ? 'Preview · Live ›' : (desks.index + 1) + ' of ' + desks.rows.length;
      pill(78, 7, 128, 33, '#22282d');
      text('‹ Fleet · ' + desks.rows.length, 142, 24, 22, '#eff6fd', 114);
      text(label, 315, 24, 22, others ? colors.waiting : '#c8ced6', 208);
    } else if (this.demo) {
      text('Preview   ·   Tap for live threads', 251, 24, 22, '#c8ced6', 370);
    } else {
      const bandwidth = paged ? 266 : 370;
      if (parts.length > 3) {
        const active = Number(working > 0) + Number(waiting > 0);
        parts.splice(active, parts.length - active, [desks.rows.length - working - waiting, 'ended', '#e4e0da']);
      }
      g.font = font(22);
      const lengths = parts.map(([n, label]) => g.measureText(n + ' ' + label).width + 20);
      const total = lengths.reduce((a, b) => a + b, 0), factor = Math.min(1, bandwidth / total);
      let x = (paged ? 209 : 251) - total * factor / 2;
      parts.forEach(([n, label, color], j) => {
        const w = lengths[j] * factor;
        if (color === colors.waiting && desks.requestAfter(selected.id)) {
          this.waitHit = {x, y:0, w, h:44};
          pill(x + 2, 7, w - 4, 33, '#382e0b');
        }
        text(n + ' ' + label, x + w / 2, 24, 22, color, w - 10);
        x += w;
      });
      if (paged) text((start / 9 + 1) + ' / ' + Math.ceil(desks.rows.length / 9) + '  ›', 395, 24, 22, '#c0eaf9', 80);
    }
    const labelSize = shot ? 27 : labelHeight(desks) - 6;
    // The pose changes every frame. Measure text only when the roster or
    // selection changes. Desks.apply replaces the row objects on rename.
    if (this.copy?.selected !== selected || this.copy.pinned !== pinned || this.copy.shot !== shot) {
      const measure = s => g.measureText(s).width;
      g.font = font(labelSize);
      // Reserve checkmark space consistently so a change of state
      // never changes which two short names look alike.
      const names = captions(page, (shot ? 478 : boxes[0].w) - 40, measure);
      g.font = font(22);
      const lines = titleLines(selected.title || selected.shortName || selected.client, 328, measure);
      g.font = font(labelSize);
      const widths = new Map([...names].map(([id, name]) => [id, g.measureText(name).width]));
      this.copy = { selected, pinned, shot, names, widths, lines };
    }
    // Move the same pose between its seat and the full panel. The clock
    // for a knock or tea break keeps running through the transition.
    const zoom = this.zoom;
    const progress = zoom ? Math.min(1, (now - zoom.at) / zoomMs) : 1;
    if (!zoom || reduced || progress >= 1 || zoom.desks !== desks || zoom.id !== selected.id ||
        zoom.pinned !== pinned || zoom.count !== desks.rows.length) this.zoom = null;
    // Keep the Fleet's selection, sound mix and seat map intact. Only
    // the presentation moves. Draw the incoming desk last, above its peers.
    const amount = shot ? 1 - (1 - Math.min(1, (now - shot.at) / zoomMs, (shot.until - now) / zoomMs)) ** 3 : 0;
    const drawDesk = (row, i) => {
      const focused = row === selected;
      const box = boxes[i];
      if (shot && focused) {
        const full = layout(1)[0];
        for (const key of ['x', 'y', 'w', 'h']) box[key] += (full[key] - box[key]) * amount;
        shot.box = box;
      }
      if (focused && this.zoom) {
        const f = (1 - progress) ** 3;
        for (const key of ['x', 'y', 'w', 'h']) box[key] += (zoom.from[key] - box[key]) * f;
      }
      const {x, y, w, h} = box;
      const color = colors[row.status], waiting = row.status === 'waiting', done = row.status === 'done';
      const phase = deskPhase(row, now, reduced);
      const age = now - row.since;
      const head = waiting && row.request === (this.demo ? desks.head : this.attention);
      // A second request can be minutes old when the board starts its
      // knock. Its elapsed label still counts from the original request.
      const beat = this.demo ? age : now - this.headSince;
      // Make room for the double knock. The open palm leans in more
      // gently, and the plan stays level while Boop thinks.
      const lift = head && !reduced && row.kind !== 'plan'
        ? Math.max(0, Math.min(1, (beat - 230) / 420, (1730 - beat) / 430)) : 0;
      const size = .94 + (waiting ? .04 : 0) + (row.kind === 'question' ? .06 : .14) * lift;
      const band = labelSize + 6, artH = h - band;
      const sw = Math.min(w + 6, Math.min(w, artH * 220 / 134) * size), sh = sw * 134 / 220;
      // Grow the knock upwards from the desk. The label stays still.
      const cx = x + w / 2, bottom = y + artH;
      if (focused || waiting || row.status === 'failed') {
        const glow = g.createRadialGradient(cx, bottom - sh * .19, 0, cx, bottom - sh * .19, sw * .49);
        glow.addColorStop(0, color + (waiting ? '57' : '24')); glow.addColorStop(1, color + '00');
        g.fillStyle = glow; g.fillRect(x, y, w, h);
      }
      const held = this.down?.body === row.id && this.down.desks === desks;
      const pet = row.pet, agePet = pet ? now - pet.at : Infinity;
      // A waiting desk keeps its actual knock and timer. Give it a contact
      // highlight instead, also used for still poses under Reduce Motion.
      const reaction = !waiting && !reduced && pet && agePet < pet.strip.count * pet.strip.period;
      if (held || (!reaction && agePet < 260)) {
        g.strokeStyle = waiting ? colors.waiting : '#bce8ff';
        g.lineWidth = 3;
        g.beginPath();
        g.roundRect(x + 1.5, y + 1.5, w - 3, artH - 3, Math.min(24, artH / 3));
        g.stroke();
      }
      const sign = !reaction && phase === 'celebrate', rest = !reaction && phase === 'break';
      const cup = rest && (reduced || row.rest === 'tea');
      // The live board owns the whole gesture, including the second
      // expression at 3.4 s and the quieter question and plan reminders.
      const direct = !reaction && row === liveRow;
      g.save();
      g.translate(cx - sw / 2, bottom - sh); g.scale(sw / 220, sw / 220);
      // The board's banner cuts a few pixels off the raised question
      // pose. Round that edge when showing the isolated pose up close.
      if (shot && focused && waiting && row.kind === 'question') {
        g.beginPath(); g.moveTo(0, 134); g.lineTo(0, 60);
        g.quadraticCurveTo(110, 16, 220, 60); g.lineTo(220, 134); g.closePath(); g.clip();
      }
      g.globalCompositeOperation = 'screen';
      if (direct) {
        this.paintLive(g, frame, waiting);
      } else {
        const index = reaction ? frameAt(pet.strip, agePet) : pose(row, head && !this.demo ? row.since + beat : now, reduced,
          { clock, tier: this.demo ? null : this.tier, head });
        const art = !reaction && row.status === 'working' ? this.workArt : this.art;
        const {width, height, columns} = cell;
        g.drawImage(art, index % columns * width, Math.floor(index / columns) * height, width, height,
          cup ? -12 : sign ? 15 : 0, 0, sign ? 190 : 220, sign ? 116 : 134);
      }
      g.globalCompositeOperation = 'source-over';
      if (cup && !direct) tea(g, reduced ? 0 : age);
      if (sign && !direct) doneSign(g, age);
      g.restore();
      // Mark the speaking worker without shortening its label or changing
      // focus. Leave every request, interaction and result to its own art.
      if (!desks.head && !this.attention && !reaction && row.status === 'working' &&
          (this.demo ? this.demo.voice : this.voices?.playing)?.some(v => v.id === row.id)) {
        g.save();
        g.strokeStyle = colors.working;
        g.lineWidth = 2.5;
        g.lineCap = 'round';
        for (const radius of [5, 10]) {
          g.beginPath();
          g.arc(cx + sw * .30, bottom - sh * .62, radius, -.82, .82);
          g.stroke();
        }
        g.restore();
      }
      const name = this.copy.names.get(row.id);
      const check = done ? 22 : 0;
      const width = Math.min(w - 4, this.copy.widths.get(row.id) + 14 + check);
      const left = cx - width / 2;
      if (done || waiting || focused) {
        pill(left, bottom, width, band, done ? restPlate : color);
      }
      const ink = !done && (waiting || focused) ? '#07161f' : color;
      const baseline = bottom + band / 2;
      if (done) text('✓', left + 17, baseline, labelSize, colors.done, 20);
      text(name, cx + check / 2, baseline, labelSize, ink, width - 14 - check);
      // Focus and status are independent. Selection never turns a yellow
      // request white or makes a resting nameplate brighter.
      if (focused && fleet && !shot) {
        g.fillStyle = '#ffffff';
        g.beginPath(); g.moveTo(left - 2, baseline); g.lineTo(left - 10, baseline - 6);
        g.lineTo(left - 10, baseline + 6); g.fill();
      }
      if (waiting) {
        const side = Math.min(50, Math.max(30, sh * .36));
        // Leave the knocking paw on the right unobstructed.
        const offset = Math.min(w / 2 - side / 2, sw * .34 + side / 2);
        requestBubble(g, cx - offset, Math.max(y, bottom - sh), side, row.kind);
      }
      const mark = { failed: '×', stopped: '■' }[row.status];
      if (mark) {
        const right = x + w - 21;
        pill(right - 14, y + 4, 28, 28, color);
        text(mark, right, y + 18, 22, '#07161f', 24);
      }
    };
    if (!shot) page.forEach(drawDesk);
    else {
      if (amount < 1) {
        g.globalAlpha = 1 - amount;
        page.forEach((row, i) => { if (row !== selected) drawDesk(row, i); });
        g.globalAlpha = 1;
      }
      drawDesk(selected, page.indexOf(selected));
      if (shot.kind === 'check-in') {
        // Keep the count, the precise request and the thread name visible.
        g.globalAlpha = amount;
        pill(128, 46, 246, 35, '#382e0b');
        text('Still waiting for you!', 251, 64, 23, colors.waiting, 226);
        g.globalAlpha = 1;
      }
    }
    g.fillStyle = '#35404a'; g.fillRect(33, 314, 436, 2);
    const lines = this.copy.lines;
    lines.forEach((line, i) => text(line, 251, lines.length === 1 ? 344 : 332 + i * 24, 22, '#eff6fd', 328));
    const status = selected.status === 'waiting' ? waitingLabel(selected, now) :
      deskPhase(selected, now, reduced) === 'break' && selected !== liveRow ?
        'Done · ' + restNames[reduced ? 'tea' : selected.rest] :
        selected.status === 'working' ? activities[selected.act] ?? actions.working : actions[selected.status];
    const client = selected.client === 'claude' ? 'Claude' : 'Codex';
    if (fleet) {
      text(status + (this.demo ? '' : '  ↗'), 196, 383, 22, colors[selected.status], 183);
      pill(294, 366, 104, 33, '#22282d');
      text('Focus', 346, 383, 22, '#eff6fd', 90);
    } else {
      text(client + ' · ' + status + (this.demo ? '' : '  ↗'), 251, 383, 22, colors[selected.status], 328);
    }
    if (desks.rows.length > 1) {
      text('‹', 55, 352, 36, '#c8ced6'); text('›', 447, 352, 36, '#c8ced6');
    }
    g.restore();
    if (report !== this.lastReport) {
      this.lastReport = report;
      this.say({ log: 'desks ' + report });
    }
    return true;
  }

  hit(x, y) {
    const d = this.desks, rows = d.visibleRows;
    const selected = this.spot?.id ?? d.focus;
    if (x < 0 || y < 0 || x > 502 || y > 410) return null;
    if (d.pinned != null && y < 44) {
      if (x < 208) return 'fleet';
      const other = d.otherRequest;
      return other ? 'wait/' + other.id : this.demo ? 'live' : null;
    }
    if (!this.demo && this.waitHit && inside(x, y, this.waitHit)) {
      const other = d.requestAfter(selected);
      if (other) return 'wait/' + other.id;
    }
    if (y < 44) return this.demo ? 'live' : d.rows.length > 9 && x > 352 ? 'page' : null;
    if (d.pinned == null && d.rows.length > 1 && y >= 365 && x >= 290 && x < 417) return 'focus/' + selected;
    if (y >= 314) {
      if (x < 85 || x > 417) return d.rows.length < 2 ? null : x < 85 ? 'prev' : 'next';
      return this.demo ? null : 'open/' + selected;
    }
    if (this.spot) return inside(x, y, this.spot.box) ? selected : null;
    const i = layout(rows.length).findIndex(rect => inside(x, y, rect));
    return i < 0 ? null : rows[i].id;
  }

  touch(x, y) {
    if (!this.down) {
      const desks = this.desks, target = this.hit(x, y);
      this.down = { x, y, target, desks, pinned: desks.pinned, shot: this.spot, end: {x,y} };
      if (typeof target === 'number') {
        const rows = desks.visibleRows, i = rows.findIndex(r => r.id === target);
        const box = this.spot?.box ?? layout(rows.length)[i], height = box.h - (this.spot ? 33 : labelHeight(desks));
        if (y < box.y + height) {
          this.down.body = target;
          this.down.strokePx = Math.max(12, Math.min(32, height * .22));
        }
      }
    }
    const press = this.down;
    press.end = { x, y };
    if (Math.hypot(press.x - x, press.y - y) >= (press.strokePx ?? 26)) press.dragged = true;
  }

  toggleZoom() {
    const d = this.desks;
    if (d.rows.length < 2) return;
    const rows = d.visibleRows;
    const from = this.spot?.box ?? layout(rows.length)[rows.findIndex(row => row.id === d.focus)];
    this.endSpot();
    d.pinned = d.pinned == null ? d.focus : null;
    this.zoom = { at: performance.now(), desks: d, id: d.focus, count: d.rows.length, pinned: d.pinned != null, from };
  }

  endSpot() {
    (this.demo?.auto ?? this.auto)?.interrupt(performance.now());
    this.spot = null;
  }

  release() {
    const press = this.down;
    this.down = null;
    if (!press || !this.visible || !this.enabled || this.faceDown || this.listening ||
        this.desks !== press.desks || press.pinned !== this.desks.pinned || press.shot !== this.spot) return;
    const { x, y } = press.end, d = this.desks;
    const target = this.hit(x, y);
    // A click on the enlarged Boop belongs to it even when its original
    // seat is elsewhere. Never open or pet a desk underneath a transition.
    if (press.shot) {
      if (!d.page.some(row => row.id === press.shot.id && row.status === press.shot.status &&
          row.request === press.shot.request && row.result === press.shot.result)) return;
      if (target === 'focus/' + press.shot.id && target === press.target && !press.dragged) {
        this.view('focus');
        return;
      }
      if (target != null && press.body == null && target === press.target && !press.dragged) d.focus = press.shot.id;
      if (!press.body) this.endSpot();
    }
    if (press.body != null) {
      // Stay on the original body through a rub. Never send panel coordinates
      // to the shared board: its active card or request may belong to a peer.
      const row = d.visibleRows.find(r => r.id === press.body);
      if (!row || this.hit(press.x, press.y) !== row.id ||
          (!press.dragged && this.hit(x,y) !== row.id)) return;
      this.endSpot();
      const now = performance.now(), stroke = !!press.dragged;
      // Same run as Behaviour::tap, counted separately for each little Boop.
      const run = stroke ? 0 : row.pet && now - row.pet.at < 3000 ? row.pet.run + 1 : 1;
      const strip = stroke ? touches.stroke : run >= 3 ? touches.tap_spam : touches.poked;
      row.pet = {at: now, strip, run};
      d.focus = row.id;
      if (!this.demo) {
        this.say({desk: row.id, pet: stroke ? 'stroke' : 'poke'});
        if (!stroke && this.soundingDesks(now).includes(row)) this.pokeSound = row.pet;
      }
      return;
    }
    if (press.y >= 314 && Math.abs(press.x - x) > 65 && Math.abs(press.y - y) < 55) {
      const by = Math.sign(press.x - x);
      if (d.pinned == null && d.rows.length > pageSize) d.nextPage(by);
      else d.step(by);
      return;
    }
    if (press.dragged) return;
    if (target == null || target !== press.target) return;
    if (target === 'live') this.demo = null;
    else if (target === 'page') d.nextPage(1);
    else if (target === 'prev') d.step(-1);
    else if (target === 'next') d.step(1);
    else if (target === 'focus/' + d.focus || target === 'fleet') this.toggleZoom();
    else if (typeof target === 'number') d.focus = target;
    else if (target.startsWith('wait/')) {
      d.pinned = null;
      d.focus = Number(target.slice(5));
    } else if (!this.demo && d.focus > 0 && target === 'open/' + d.focus)
      this.say({ line: JSON.stringify({ t: 'ev', kind: 'drawer', did: 'pick', data: { id: d.focus } }) });
  }
}
