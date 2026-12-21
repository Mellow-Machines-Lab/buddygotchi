import { acts, cell, frameAt, pose, rests, tiers, touches, winMs, wins, workPace } from './crew-motion.js';
import { AutoView, rehearse, zoomMs } from './crew-auto.js';
import { ThreadRow, labelY } from './crew-row.js';

// Multi-thread trial for the Mac's floating window. One firmware board still
// drives the sound and the ordinary view. Neither the previews nor a layout
// change can send a hook, play a second alert or answer an agent.
const pageSize = 9;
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
const finished = row => ['done', 'failed', 'stopped'].includes(row.status);
// MomentOutput.replyMoves are turn endings, even without a clickable name.
const turnReplies = new Set(['nod', 'nod-full', 'nod-relieved', 'tilt', 'wince']);
export const colors = { working: '#ffffff', waiting: '#ffda38', done: '#a5c7b1', failed: '#ff886f', stopped: '#c1bdd1' };
export const restPlate = '#29332f';
const actions = { working: 'Working', waiting: 'Needs you', done: 'Done', failed: 'Failed', stopped: 'Stopped' };
const kinds = { plan: 'Review plan', approve: 'Needs approval', question: 'Question' };
const rowKinds = { ...kinds, question: 'Needs input' };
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
      // Roster refreshes, attention and reordering must not rewind a title.
      row.titleAt = was && deskTitle(was) === deskTitle(row) ? was.titleAt : now;
      // The Mac sets the reminder deadline only for the front request.
      if (Number.isFinite(r.checkInAt)) row.checkInAt = now + (r.checkInAt - wall);
      if (Number.isFinite(r.setbackAt)) row.setbackSince = was?.setbackAt === r.setbackAt
        ? was.setbackSince : now - Math.max(0, wall - r.setbackAt);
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
        Object.assign(row, { turn, win: unchanged ? was.win : turn % wins.length, rest: rests[turn % rests.length] });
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
  // A featured session can come from any row page. The comparison grid
  // still limits close-ups to its own page. AutoView only reads this data.
  camera(all) {
    if (!all) return this;
    const {rows,head,pinned} = this;
    return {rows,head,pinned,page:rows};
  }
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

export function waitingLabel(row, now, labels = kinds) {
  const seconds = Math.max(0, Math.floor((now - row.since) / 1000));
  const label = labels[row.kind] ?? actions.waiting;
  if (seconds < 5) return label;
  return label + ' · ' + (seconds < 60 ? seconds + 's' : Math.floor(seconds / 60) + 'm');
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

// Older trials stored local aliases. Always show the current thread title
// when available, including for sessions renamed in those trials.
const deskTitle = row => row.title || row.shortName || row.client;

// Hold both ends, then return directly to the start. Move the original
// shaped text under a fixed clip, keeping the dot, arrow and hit area still.
function drawTitle(g, title, x, y, size, color, width, age, reduced, fallback) {
  g.font = font(size);
  g.textBaseline = 'middle';
  g.fillStyle = color;
  const excess = g.measureText(title).width - width;
  if (reduced || excess <= 0) {
    g.textAlign = 'center';
    const still = fallback ?? (excess <= 0 ? title : fit(title,width,s=>g.measureText(s).width));
    g.fillText(still,x,y);
    return;
  }
  const speed = size * 1.65 / 1000;
  const travel = excess / speed;
  const elapsed = Math.max(0,age) % (1400 + travel + 1600);
  const offset = Math.min(excess,Math.max(0,elapsed - 1400) * speed);
  const left = x - width / 2;
  g.save();
  g.beginPath();
  g.rect(left,y-size*.72,width,size*1.44);
  g.clip();
  // Fade only the edge with more text beyond it. The first and last
  // characters become fully opaque while resting at their respective ends.
  const ink = g.createLinearGradient(left,0,left+width,0);
  const fade = Math.min(size * .6 / width,.2);
  ink.addColorStop(0,offset > 0 ? color+'00' : color);
  ink.addColorStop(fade,color);
  ink.addColorStop(1-fade,color);
  ink.addColorStop(1,offset < excess ? color+'00' : color);
  g.fillStyle = ink;
  g.textAlign = 'left';
  g.fillText(title,left-offset,y);
  g.restore();
}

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

// With motion reduced, make clipped titles distinct in stable ID order.
export function captions(page, width, measure) {
  const labels = new Map(), used = new Set();
  for (const row of [...page].sort((a, b) => a.id - b.id)) {
    const name = deskTitle(row);
    const suffix = name.match(/[\s·-]*\d{1,4}$/u)?.[0] ?? '';
    let label = fit(name.slice(0, name.length - suffix.length), width, measure, suffix);
    for (let n = 2; used.has(label.normalize().toLowerCase()); n++)
      label = fit(name, width, measure, ' ' + n);
    labels.set(row.id, label);
    used.add(label.normalize().toLowerCase());
  }
  return labels;
}

// Both live and thumbnail poses share this 220 × 134 prop space.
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
  rowEnabled = true;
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

  // Send only the ID of a real foreground desk. The shared board needs
  // no target override in the comparison grid or previews.
  reportDesk(id) {
    const focusDesk = Number.isSafeInteger(id) && id > 0 ? id : 0;
    if (focusDesk === (this.reportedDesk ?? 0)) return;
    this.reportedDesk = focusDesk;
    this.say({focusDesk});
  }

  reset() {
    this.reportDesk(0);
    this.reading = null;
    this.feelings = readFeelings();
    this.cancelTouch();
    this.focusRig?.stop();
    this.strip = this.live.strip = null;
    this.spot = this.zoom = this.demo = this.reportedView = null;
    this.auto = new AutoView();
    this.moments.clear();
    this.previewID = this.attention = null;
    this.talkDesk = undefined;
    this.listening = false;
    this.listenChanged = -Infinity;
    this.listenUntil = this.replyUntil = 0;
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

  // Keep the Boop under the user's finger through BOOT's hold threshold.
  // Only talk_on (or the Mac's listening command) starts the expression.
  button(down) {
    if (this.listening) return;
    // undefined means no press. null is a press without a live owner.
    if (!down) this.talkDesk = undefined;
    else if (this.talkDesk === undefined)
      this.talkDesk = this.visible && !this.demo ? this.strip?.shown ?? null : null;
  }

  listen(on, waiting = false) {
    const now = performance.now();
    if (on && !this.listening) {
      this.button(true);
      this.cancelTouch();
    }
    if (!on) this.talkDesk = undefined;
    if (on !== this.listening) this.listenChanged = now;
    this.listening = on;
    // Behaviour::kListenMs + kReplyWaitMs. The host board can still be
    // drawing its mic after release. Never lend that frame to a peer.
    this.listenUntil = on ? now + 38000 : 0;
    this.replyUntil = waiting ? now + 8000 : 0;
  }

  state(line) {
    if (!line.includes('"state"') && !line.includes('"do"')) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.t === 'do' && msg.id > 0) {
      // A spoken nudge belongs to the existing knock. Its delayed ended
      // must never cover the next turn's animation after the person replies.
      if (msg.name === 'react' && msg.args?.attn > 0) return;
      if (msg.name === 'listening') return this.listen(true);
      if (msg.name === 'stop_listening') return this.listen(false);
      if (msg.args?.say != null && msg.name !== 'call' && (this.listening || this.replyUntil))
        this.listen(false);
      // Keep the link's order through queued, cut and skipped reactions.
      // A missed ended on a reset must never grow this list indefinitely.
      if (this.moments.size >= 64) this.moments.clear();
      const outcome = msg.args?.outcome;
      const status = msg.name === 'task_complete' ?
        (outcome === 'success' ? 'done' : outcome === 'failure' ? 'failed' : 'stopped') :
        /^ack-/.test(msg.args?.clip) ? 'working' : null;
      const targeted = !!msg.args?.who || (msg.name === 'react' && turnReplies.has(msg.args?.reply));
      this.moments.set(msg.id, {id: msg.id, targeted, reply: msg.name === 'reply_ready',
        call: msg.name === 'call', greeting: !!msg.args?.greeting,
        signed: !!(msg.args?.sign || msg.args?.gold), status});
      return;
    }
    if (msg.t !== 'state') return;
    this.stateAt = performance.now();
    // A live work picture (pic) can stay up the whole turn. It should
    // still sound like work. A result or an agent's show has the floor.
    this.boardWorking = msg.base === 'working' && msg.busy > 0 && !msg.attn && !msg.card && !msg.show;
    this.workVolume = this.boardWorking && Number.isFinite(msg.vol)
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
    if (msg.kind === 'talk_on') this.listen(true);
    if (msg.kind === 'talk_off' && this.listening) this.listen(false, true);
  }

  update(snapshot, enabled, now, automatic = this.automatic) {
    this.enabled = enabled;
    this.automatic = automatic;
    this.feelings = readFeelings(snapshot?.feelings);
    this.agendaAllowed = snapshot?.agendaAllowed === true;
    this.agendaVolume = this.agendaAllowed ? snapshot.agendaVolume || 0 : 0;
    this.workSoundsAllowed = snapshot?.workSoundsAllowed === true;
    this.owners = snapshot?.owners;
    this.watched = snapshot?.watched;
    this.previewID = snapshot?.previewID;
    this.live.apply(snapshot?.rows ?? [], performance.now(), now);
    // A vanished session cannot pass the microphone to the next seat.
    if (this.talkDesk != null && (!enabled || !this.live.rows.some(r => r.id === this.talkDesk)))
      this.talkDesk = null;
    if (!enabled || !this.live.rows.length) {
      this.live.strip = null;
      this.reportDesk(0);
    } else this.live.strip?.update(this.live.rows);
    if (!enabled) this.live.pinned = null;
    if (!enabled || (!this.live.rows.length && !this.demo)) this.cancelTouch();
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
    if (this.strip && this.enabled && this.live.pinned == null && this.live.rows.length>1) {
      const seen = this.strip.visible.map(r => r.id);
      return this.live.rows.filter(r => seen.includes(r.id));
    }
    if (this.enabled) return this.live.visibleRows;
    const row = this.live.rows.find(r => r.id === this.watched && r.status === 'working');
    return row ? [{ ...row, act: this.boardAct }] : [];
  }

  preview(count) {
    this.cancelTouch();
    this.spot = this.zoom = null;
    this.demo = [-2, -1, 1, 5, 9].includes(count) && this.enabled && !this.attention && !this.live.head
      ? { count, desks: new Desks(), start: performance.now(), phase: -1,
          auto: count < 0 ? new AutoView(() => 0) : null } : null;
  }

  view(mode) {
    const d = this.desks;
    if (mode === 'focus') {
      if (!this.visible || d.pinned != null || d.rows.length < 2) return;
      if (this.spot && !this.strip) {
        if (!d.page.some(row => row.id === this.spot.id)) return;
        d.focus = this.spot.id;
      }
      if (this.strip) {
        d.pinned = d.focus = this.strip.center;
        this.endSpot();
      } else this.toggleZoom();
    } else if (mode === 'auto' || mode === 'fleet') {
      if (mode === 'auto' && !this.automatic && !this.demo && !d.head && this.rowEnabled) {
        d.strip ??= new ThreadRow();
        d.strip.update(d.rows);
        d.strip.select(d.focus,performance.now());
      }
      this.automatic = mode === 'auto';
      if (this.demo?.auto) this.preview(0);
      if (this.strip) {
        this.desks.pinned = null;
        this.strip.manual = null;
        this.strip.hold = 0;
      } else if (this.desks.pinned != null) this.toggleZoom();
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
    if (this.listening && now >= this.listenUntil) this.listen(false);
    const speaker = this.demo ? null : this.talkDesk;
    const desks = this.desks;
    const reduced = this.reduced.matches || this.quietMotion;
    // A menu preview borrows the whole board only for its own command.
    // The roster and the link may arrive in either order. A queued
    // preview waits its turn, and an ended one cannot hide Fleet again.
    const preview = !reduced && !this.attention && !this.live.head && this.previewID > 0 &&
      this.moments.keys().next().value === this.previewID;
    const soloDone = desks.rows.length === 1 && desks.rows[0].status === 'done';
    const live = !this.suspended && now - this.stateAt < 22000 &&
      (speaker != null || (soloDone ? this.canRestAlone : desks.multi));
    const shown = this.enabled && !this.focusRig?.failed && (speaker != null || (!this.listening && !preview)) &&
      this.art.naturalWidth > 0 && this.workArt?.naturalWidth > 0 && (this.demo || live);
    if (this.visible !== !!shown) { this.visible = !!shown; this.light(); }
    const pinned = desks.pinned != null, canFocus = !!shown && desks.rows.length > 1;
    if (this.reportedView?.focus !== pinned || this.reportedView?.canFocus !== canFocus) {
      this.reportedView = {focus: pinned, canFocus};
      this.say(this.reportedView);
    }
    const boardListening = this.listening || now < this.replyUntil;
    const liveRow = frame && !this.demo && !reduced && !boardListening ? this.liveDesk() : null;
    // Auto follows the featured desk. The explicit Fleet menu retains the
    // comparison grid. A pinned desk still has the row for switching.
    const feature = !!(this.rowEnabled && shown && desks.rows.length && (speaker != null || this.automatic || pinned || this.demo?.auto));
    if (feature) desks.strip ??= new ThreadRow();
    this.strip = feature ? desks.strip : null;
    if (this.strip) this.zoom = null;
    const motion = shown && speaker == null && !reduced && !this.faceDown && !this.zoom &&
      (!this.down || (this.spot != null && this.down.shot === this.spot));
    const moment = this.moments.values().next().value;
    // Consume events even behind a preview or a manual pin. Reveal a
    // request only when the roster and the board agree on its identity.
    const active = this.auto?.frame(this.live.camera(this.strip && !this.demo), now, {
      enabled: !!(this.automatic && motion && !this.demo && this.backlight && !this.previewID),
      // A result card can arrive with the very turn that earned the win.
      // The silent rig can celebrate while the main board shows its card.
      head: this.attention, headSince: this.headSince, moment, owner: liveRow,
      voices: this.voices?.playing, presenting: this.presenting
    });
    const shot = this.demo ? this.demo.auto?.frame(desks.camera(this.strip), now, {
      enabled: motion, head: desks.head, headSince: desks.rows.find(r => r.status === 'waiting')?.since,
      voices: this.demo.voice, rehearsal: true
    }) : active;
    this.spot = shot ?? null;
    if (!this.visible) {
      this.reading = null;
      // One worker uses the primary firmware, without the Fleet overlay.
      // Bind a direct work question to that worker even with older idle
      // sessions in the drawer. This is independent of speech volume.
      const solo = desks.rows.length === 1 ? desks.rows[0] : null;
      const current = this.enabled && this.automatic && !this.demo && !this.previewID &&
        !this.suspended && !this.faceDown && this.backlight && now - this.stateAt < 22000 &&
        this.boardWorking && solo?.status === 'working' && solo.id === this.watched;
      this.reportDesk(current && (!this.listening || this.reportedDesk === solo.id) ? solo.id : 0);
      this.cancelTouch();
      this.focusRig?.stop();
      this.zoom = null;
      this.lastReport = '';
      return false;
    }
    const strip = this.strip;
    const choice = strip?.frame(desks,shot,now,reduced,this.down,speaker);
    const page = choice ? [choice.source] : desks.visibleRows, start = desks.start;
    const selected = choice?.source ?? page.find(r => r.id === shot?.id) ?? desks.rows[desks.index];
    const fleet = !pinned && desks.rows.length > 1;
    const boxes = layout(page.length), g = this.ctx;
    const clock = desks.workTime(now);
    const count = status => desks.rows.filter(r => r.status === status).length;
    const working = count('working'), waiting = count('waiting'), done = count('done');
    const breaks = (strip ? desks.rows : page).filter(row => deskPhase(row, now, reduced) === 'break').length;
    // A last page with one remaining seat is also a full-size view.
    // Cover both directions of a zoom, even after the pin is released.
    const zoom = this.zoom;
    const progress = zoom ? Math.min(1, (now - zoom.at) / zoomMs) : 1;
    if (!zoom || reduced || progress >= 1 || zoom.desks !== desks || zoom.id !== selected.id ||
        zoom.pinned !== pinned || zoom.count !== desks.rows.length) this.zoom = null;
    const large = !!(strip || page.length === 1 || shot || this.zoom);
    // Let the host play a Moment on its own desk, including acknowledgements.
    // A touch keeps its recoil unless the primary board is holding up
    // words. In that case keep the sign and its expression together.
    const ownsMoment = liveRow === selected && (selected.status === 'waiting' ||
      (moment && (moment.signed || !this.focusRig?.reacting(now))));
    if (ownsMoment && moment?.signed && this.focusRig) this.focusRig.expression = null;
    const featured = large && !(ownsMoment && selected.status === 'waiting');
    const still = !!(reduced || this.faceDown || !this.backlight);
    const liveFrame = this.focusRig?.frame(featured ? selected : null, this.mood, this.tier, working, now,
      !!this.listening,this.feelings,still,!!this.demo && selected.request === desks.head);
    const focusedFrame = !ownsMoment && liveFrame;
    if (focusedFrame && shot?.kind === 'done' && shot.id === selected.id)
      shot.until = selected.since + winMs(selected);
    // No eligible frame means the primary firmware owns the whole screen.
    // Never borrow a different desk's frame or stretch a captured cell.
    if (large && !focusedFrame && liveRow !== selected) {
      this.visible = false;
      this.reportDesk(0);
      this.cancelTouch();
      return false;
    }
    this.reportDesk(!this.demo && !preview && (choice || pinned || shot) ? selected?.id : 0);
    let bodyTarget = null;
    if (this.focusRig) this.focusRig.bounds = null;
    const report = (this.demo ? 'preview' : 'live') + ' total=' + desks.rows.length + ' working=' + working +
      ' waiting=' + waiting + ' done=' + done + ' failed=' + count('failed') + ' stopped=' + count('stopped') +
      ' tea=' + breaks + (pinned ? ' focus=' + (this.demo ? desks.pinned : 'on') : '') +
      (strip ? ' center=' + selected.id + ' row=' + (strip.page+1) : '') +
      (shot ? ' spot=' + shot.kind : '') + (focusedFrame ? ' rig=live' : '');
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
    if (!strip) {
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
    }
    const labelSize = shot ? 27 : labelHeight(desks) - 6;
    // Cache the static layout separately from the scrolling position.
    if (!strip && (this.copy?.selected !== selected || this.copy.pinned !== pinned ||
        this.copy.shot !== shot || this.copy.reduced !== reduced)) {
      const measure = s => g.measureText(s).width;
      g.font = font(labelSize);
      const names = reduced ? captions(page, (shot ? 478 : boxes[0].w) - 40, measure) :
        new Map(page.map(r => [r.id,deskTitle(r)]));
      g.font = font(22);
      const title = selected.title || deskTitle(selected);
      const lines = titleLines(title, 328, measure);
      const clipped = lines.join('').replace(/\s/g,'') !== title.replace(/\s/g,'');
      g.font = font(labelSize);
      const widths = new Map([...names].map(([id, name]) => [id, g.measureText(name).width]));
      this.copy = { selected, pinned, shot, names, widths, lines, title, clipped, reduced };
    }
    // Move the same pose between its seat and the full panel. The clock
    // for a knock or tea break keeps running through the transition.
    // Keep the Fleet's selection, sound mix and seat map intact. Only
    // the presentation moves. Draw the incoming desk last, above its peers.
    const amount = shot ? 1 - (1 - Math.min(1, (now - shot.at) / zoomMs, (shot.until - now) / zoomMs)) ** 3 : 0;
    const drawDesk = (row, i) => {
      const focused = row === selected;
      // Anchor the keyboard while the worker grows or makes room for the mic.
      const box = strip ? {x:6,y:row.status === 'working' ? -40 : -55,w:490,h:278} : boxes[i];
      if (!strip && shot && focused) {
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
      const band = strip ? 0 : labelSize + 6, artH = h - band;
      const enter = strip ? Math.min(1,(now-strip.changed)/240) : 1;
      const ease = (1-enter)**3;
      let poseScale = strip ? (waiting ? .87 : .93) : 1;
      if (strip && row.status === 'working') {
        // Ease down as the mic appears. Wait out the firmware's 200 ms
        // prop fade before growing back into the space under the title.
        const elapsed = reduced ? Infinity : now - (this.listenChanged ?? -Infinity);
        const room = this.listening ? 1 - elapsed / 100 : (elapsed - 220) / 160;
        poseScale += .08 * Math.max(0, Math.min(1, room));
      }
      const sw = Math.min(w + 6, Math.min(w, artH * 220 / 134) * size) * (1-.13*ease)*poseScale, sh = sw * 134 / 220;
      // Grow the knock upwards from the desk. The label stays still.
      const cx = x + w / 2, bottom = y + artH;
      if (focused || waiting || row.status === 'failed') {
        const glow = g.createRadialGradient(cx, bottom - sh * .19, 0, cx, bottom - sh * .19, sw * .49);
        const glowColor = strip && row.status==='working' ? '#60baff' : color;
        glow.addColorStop(0, glowColor + (waiting ? '57' : '24')); glow.addColorStop(1, glowColor + '00');
        g.fillStyle = glow; g.fillRect(x, y, w, h);
      }
      const held = this.down?.body === row.id && this.down.desks === desks;
      const pet = row.pet, agePet = pet ? now - pet.at : Infinity;
      // A pet never replaces an active desk with an idle reaction strip.
      // The live rig can pull a face while typing. Recorded workers keep
      // their work clock and show a contact highlight, just like a knock.
      const rig = focused && focusedFrame;
      const enlarged = focused && large;
      const reaction = !enlarged && finished(row) && !reduced && pet && !pet.live && agePet < pet.strip.count * pet.strip.period;
      if (!strip && !rig && (held || (!reaction && agePet < 260))) {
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
      const direct = !rig && !reaction && row === liveRow;
      const banner = waiting && (direct || (rig && this.demo && head && !still));
      g.save();
      g.translate(cx - sw / 2, bottom - sh); g.scale(sw / 220, sw / 220);
      // The board's banner cuts a few pixels off the raised question
      // pose. Round that edge when showing the isolated pose up close.
      if (strip && banner) {
        // Round the exposed edge below the firmware's alert banner.
        g.beginPath(); g.moveTo(0,134); g.lineTo(0,74);
        g.quadraticCurveTo(110,8,220,74); g.lineTo(220,134); g.closePath(); g.clip();
      } else if (shot && !strip && focused && waiting && row.kind === 'question') {
        g.beginPath(); g.moveTo(0, 134); g.lineTo(0, 60);
        g.quadraticCurveTo(110, 16, 220, 60); g.lineTo(220, 134); g.closePath(); g.clip();
      }
      g.globalCompositeOperation = 'screen';
      if (rig || direct) {
        // Keep the eyes above the sign and invert the same fit for touch.
        const fit = sign && rig ? .87 : 1;
        if (enlarged && !still && !this.listening && this.focusRig) {
          const bounds = {cx, bottom: bottom - sh * (1 - fit), scale: sh * fit / 324};
          // The primary board and waiting poses only accept visual drags.
          // Ordinary desks keep their own touch and expression handling.
          const visual = direct ? this.primary : waiting ? this.focusRig.board : null;
          if (rig && !waiting) this.focusRig.bounds = bounds;
          if (visual || this.focusRig.bounds)
            bodyTarget = {id:row.id, status:row.status, request:row.request, bounds, visual};
        }
        g.save();
        if (fit < 1) { g.translate(110 * (1 - fit), 0); g.scale(fit, fit); }
        this.paintLive(g, rig || frame, banner);
        g.restore();
      } else if (!enlarged) {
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
      if (strip) {
        if (waiting) requestBubble(g,77,96,45,row.kind);
        return;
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
      drawTitle(g,name,cx + check / 2,baseline,labelSize,ink,width - 14 - check,now-row.titleAt,reduced);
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
    if (strip) {
      drawDesk(selected,0);
      this.drawRow(strip,selected,now,clock,reduced,text,pill,shot);
    } else {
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
      const {lines,title} = this.copy;
      const elapsed = this.titleAge(selected,title,328,now);
      if (!reduced && this.copy.clipped)
        drawTitle(g,title,251,344,22,'#eff6fd',328,elapsed,false);
      else lines.forEach((line, i) => text(line, 251, lines.length === 1 ? 344 : 332 + i * 24, 22, '#eff6fd', 328));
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
    }
    g.restore();
    this.setBodyTarget(bodyTarget);
    if (report !== this.lastReport) {
      this.lastReport = report;
      this.say({ log: 'desks ' + report });
    }
    return true;
  }

  titleAge(selected,title,width,now) {
    const prior = this.reading;
    if (!prior || prior.id !== selected.id || prior.title !== title || prior.width !== width)
      this.reading = {id:selected.id,title,width,at:now};
    return now - this.reading.at;
  }

  // In Auto the selected thread and its peers share one screen. The title
  // is the only way to open a thread. Thumbnails never send a pet or pick.
  drawRow(row, selected, now, clock, reduced, text, pill, shot) {
    const g = this.ctx, picked = row.order.find(r => r.id === selected.id);
    const asking = row.order.filter(r => r.status === 'waiting');
    const count = asking.length;
    const tint = picked.tint, status = selected.status;
    row.badge = null;
    const state = status === 'waiting' ? waitingLabel(selected,now,rowKinds) :
      deskPhase(selected,now,reduced) === 'break' ? 'Done · ' + restNames[reduced ? 'tea' : selected.rest] :
      status === 'working' ? activities[selected.act] ?? actions.working : actions[status];
    const title = deskTitle(selected);
    // The linked title and activity read as one caption. An incoming
    // request never narrows the title or restarts its scroll.
    const cx = 251, sizeTitle = 26;
    g.font = font(sizeTitle);
    const width = Math.min(354,g.measureText(title).width);
    row.left = cx-width/2-28;
    row.right = cx+width/2+30;
    pill(cx-width/2-21,labelY-6,12,12,tint);
    drawTitle(g,title,cx,labelY,sizeTitle,'#f1f6fc',width,this.titleAge(selected,title,width,now),reduced);
    if (!this.demo) text('↗',cx+width/2+18,labelY+1,22,'#a5bfd4',24);
    if (count) {
      row.badge = 306;
      pill(312,19,134,38,'#382f0d');
      text(count + (count===1 ? ' needs you' : ' need you'),379,38,20,colors.waiting,119);
    }
    // A live worker already has the pack's listening indicator above its head.
    const caption = this.listening && (reduced || status !== 'working') ? 'Listening · ' + state :
      shot?.kind==='check-in' && shot.id === selected.id ? 'Still waiting for you' :
      (this.demo ? 'Preview' : selected.client === 'claude' ? 'Claude' : 'Codex') + ' · ' + state;
    text(caption,cx,labelY+29,22,status==='working' ? '#a8bdcf' : colors[status],398);
    g.fillStyle='#26323f'; g.fillRect(38,297,426,1);

    const n = row.slots.length, paged = row.order.length > 9;
    const size = n<=4 ? 16 : n<=6 ? 15 : 14;
    const labelWidth = row.slots[0].w - (n>6 ? 6 : 12);
    const slotKey = row.slots.map(s=>s.row.id).join(',');
    if (reduced && (row.copy?.rows !== row.snapshot || row.copy.page !== row.page || row.copy.slotKey!==slotKey)) {
      g.font = font(size);
      row.copy = {rows:row.snapshot,page:row.page,slotKey,names:captions(row.slots.map(s=>s.row),labelWidth,s=>g.measureText(s).width)};
    }
    const drag = this.down?.row === row && this.down.dragged && typeof this.down.target === 'number' ? this.down : null;
    const mini = ({row:r,x,w}) => {
      const active = r.id===selected.id, moving = drag?.target===r.id;
      if (moving) x = Math.max(42,Math.min(460,drag.end.x));
      const asking = r.status==='waiting', complete = r.status==='done';
      const sw = Math.min(w*1.05,103), sh = sw*cell.height/cell.width;
      const base = (n>6 ? 357 : 365) - (moving ? 9 : 0);
      const top = base - sh*.78;
      if (active || moving) {
        g.fillStyle='#102332';
        g.beginPath(); g.roundRect(x-w*.46,306,w*.92,83,Math.min(19,w*.36)); g.fill();
        pill(x-w*.21,387,w*.42,3,'#d3edff');
      }
      const index = pose(r.source,now,reduced,{clock,tier:this.demo ? null : this.tier,head:asking && r.id===row.head});
      const art = r.status==='working' ? this.workArt : this.art;
      g.save();
      g.globalCompositeOperation='screen';
      g.globalAlpha = complete && !active ? .72 : 1;
      g.drawImage(art, index%cell.columns*cell.width, Math.floor(index/cell.columns)*cell.height,
        cell.width,cell.height,x-sw/2,base-sh,sw,sh);
      g.restore();
      // Keep the name's full width. Thread identity sits on the left,
      // opposite the request or outcome badge. Selection has its own line.
      const diameter = n>6 ? 8 : 10;
      const dotX = x-Math.min(w*.36,39)-diameter/2, dotY = n>6 ? 311 : 315;
      pill(dotX-1.5,dotY-1.5,diameter+3,diameter+3,'#081018');
      pill(dotX,dotY,diameter,diameter,r.tint);
      const side = n>6 ? 17 : 21;
      const right = x+Math.min(w*.31,31), y = Math.max(308,top-3);
      if (asking) requestBubble(g,right,y,side,r.kind);
      else if (complete || r.status==='failed' || r.status==='stopped') {
        pill(right-side/2,y,side,side,colors[r.status]);
        text(complete ? '✓' : r.status==='failed' ? '×' : '■',right,y+side/2,side*.78,'#0c1b19',side);
      }
      if (moving) return;
      const textColor = asking ? colors.waiting : complete ? colors.done : active ? '#ffffff' : '#b7c6d6';
      drawTitle(g,deskTitle(r),x,n>6 ? 370 : 374,size,textColor,labelWidth,
        now-r.titleAt-(Math.abs(r.id)%4)*350,reduced,reduced ? row.copy.names.get(r.id) : null);
    };
    row.slots.forEach(slot => { if (drag?.target !== slot.row.id) mini(slot); });
    const held = row.slots.find(slot => slot.row.id===drag?.target);
    if (held) mini(held);
    if (paged) {
      text('‹',32,337,31,'#d9e5ee',24); text('›',470,337,31,'#d9e5ee',24);
      text((row.page+1)+' / '+Math.ceil(row.order.length/9),251,397,13,'#98acbe',98);
    }
  }

  endBodyTouch(press) {
    if (!press) return;
    press.contact?.visual?.endDrag();
    press.contact = null;
    this.focusRig?.release(press);
  }

  cancelTouch() {
    if (this.down) this.ignoreUntilUp = true;
    this.endBodyTouch(this.down);
    this.bodyTarget = this.down = this.pokeSound = null;
  }

  sameBody(press,target) {
    return target && press.desks === this.desks && press.body === target.id &&
      press.status === target.status && press.request === target.request;
  }

  bodyTouch(press,x,y) {
    const target = this.bodyTarget;
    if (!this.sameBody(press,target)) return;
    press.contact ??= target;
    const {visual,bounds} = press.contact;
    if (visual) visual.drag(...this.focusRig.point(bounds,x,y));
    else this.focusRig.touch(press,x,y);
  }

  // If a sign appears or clears under a finger, move the same gesture
  // between renderers. Never pass a stroke to a different desk or request.
  setBodyTarget(target) {
    this.bodyTarget = target;
    const p = this.down;
    if (!p?.contact) return;
    if (!this.sameBody(p,target)) {
      this.endBodyTouch(p);
      return;
    }
    if (p.contact.visual === target.visual && (target.visual || this.focusRig.pressed === p)) return;
    this.endBodyTouch(p);
    this.bodyTouch(p,p.x,p.y);
    if (p.end.x !== p.x || p.end.y !== p.y) this.bodyTouch(p,p.end.x,p.end.y);
  }

  rowTouch(row,x,y) {
    if (!this.down) {
      const target = row.hit(x,y,!!this.demo);
      const source = this.desks.rows.find(r => r.id === row.center);
      this.down = {row,desks:this.desks,target,x,y,center:row.center,front:row.request,status:source?.status,
        request:source?.request,body:target==='body' ? row.center : null};
    }
    const p = this.down;
    p.end = {x,y};
    if (p.body!=null && p.row===row) this.bodyTouch(p,x,y);
    if (Math.hypot(x-p.x,y-p.y) >= (p.body!=null ? 28 : 14)) p.dragged = true;
  }

  rowRelease(p) {
    const {row,desks,target,center,end:{x,y}}=p, now=performance.now();
    if (row!==this.strip || desks!==this.desks || !this.visible || !this.enabled ||
        this.faceDown || this.listening || (this.suspended && !this.demo)) return;
    const selected = desks.rows.find(r=>r.id===center);
    const goal = row.hit(x,y,!!this.demo);
    if (p.body!=null || target==='open') {
      if (!selected || center!==row.center || selected.status!==p.status || selected.request!==p.request) return;
      if (p.body!=null) {
        if (!p.dragged && goal!=='body') return;
        row.hold = now + 1450;
        this.petDesk(selected,desks,now,!!p.dragged,true);
      } else if (!this.demo && center>0 && !p.dragged && goal===target)
        this.say({line: JSON.stringify({t:'ev',kind:'drawer',did:'pick',data:{id:center}})});
      return;
    }
    if (p.dragged) {
      if (p.y>=300 && Math.abs(y-p.y)<60) {
        if (typeof target==='number' && typeof goal==='number') row.move(target,goal);
        else if (row.order.length>9 && Math.abs(x-p.x)>55) row.turn(Math.sign(p.x-x));
      }
      return;
    }
    if (target==null || target!==goal) return;
    if (target==='exit') { this.preview(0); return; }
    if (target==='next' || target==='prev') { row.turn(target==='next' ? 1 : -1); return; }
    const waits = row.order.filter(r => r.status==='waiting');
    const id = target==='wait' ? waits[(waits.findIndex(r=>r.id===center)+1)%waits.length]?.id : target;
    if (!desks.rows.some(r=>r.id===id)) return;
    this.endSpot();
    // A request arriving under a held finger survives the release.
    row.select(id,now,p.front);
    desks.focus = id;
    if (desks.pinned!=null) desks.pinned = id;
  }

  petDesk(row,d,now,stroke,live) {
    const previous = row.pet;
    const run = stroke ? 0 : previous && now - previous.at < 3000 ? previous.run + 1 : 1;
    const strip = stroke ? touches.stroke : run >= 3 ? touches.tap_spam : touches.poked;
    row.pet = {at:now,strip,run};
    if (live && row.status!=='waiting' && this.focusRig?.bounds)
      this.focusRig?.react(row.id,row.pet,previous,this.mood,this.feelings);
    d.focus = row.id;
    if (!this.demo) {
      const feedback = {desk:row.id,pet:stroke ? 'stroke' : 'poke'};
      if (row.pet.face) feedback.face = row.pet.face;
      this.say(feedback);
      if (!stroke && this.soundingDesks(now).includes(row)) this.pokeSound = row.pet;
    }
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
    if (this.listening || this.ignoreUntilUp || !this.visible) return;
    if (this.strip || this.down?.row) {
      if (this.strip && (!this.down || this.down.row===this.strip)) this.rowTouch(this.strip,x,y);
      return;
    }
    if (!this.down) {
      const desks = this.desks, target = this.hit(x, y);
      this.down = { x, y, target, desks, pinned: desks.pinned, shot: this.spot, end: {x,y} };
      if (typeof target === 'number') {
        const rows = desks.visibleRows, i = rows.findIndex(r => r.id === target);
        const box = this.spot?.box ?? layout(rows.length)[i], height = box.h - (this.spot ? 33 : labelHeight(desks));
        if (y < box.y + height) {
          this.down.body = target;
          this.down.status = rows[i].status;
          this.down.request = rows[i].request;
          this.down.strokePx = Math.max(12, Math.min(32, height * .22));
        }
      }
    }
    const press = this.down;
    press.end = { x, y };
    if (press.body != null) this.bodyTouch(press, x, y);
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
    this.ignoreUntilUp = false;
    const press = this.down;
    this.down = null;
    this.endBodyTouch(press);
    if (press?.row) return this.rowRelease(press);
    if (this.strip) return;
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
      // In the comparison grid a poke belongs to the same desk even
      // if work stops mid-tap. A pinned pose also owns its request.
      const row = d.visibleRows.find(r => r.id === press.body);
      if (!row || (press.pinned === row.id && (row.status !== press.status || row.request !== press.request)) ||
          this.hit(press.x, press.y) !== row.id ||
          (!press.dragged && this.hit(x,y) !== row.id)) return;
      this.endSpot();
      this.petDesk(row,d,performance.now(),!!press.dragged,this.focusRig?.id===row.id);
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
