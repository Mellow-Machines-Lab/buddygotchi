// Multi-thread trial for the Mac's floating window. One firmware board still
// drives the sound and the ordinary view. Neither the previews nor a layout
// change can send a hook, play a second alert or answer an agent.
const pageSize = 9;
const finished = row => ['done', 'failed', 'stopped'].includes(row.status);
export const colors = { working: '#ffffff', waiting: '#ffda38', done: '#a5c7b1', failed: '#ff886f', stopped: '#c1bdd1' };
export const restPlate = '#29332f';
const actions = { working: 'Working', waiting: 'Needs you', done: 'Done', failed: 'Failed', stopped: 'Stopped' };
const kinds = { plan: 'Review plan', approve: 'Needs approval', question: 'Question' };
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
  seen = new Set();
  nextKnock = 0;

  apply(rows, now) {
    // Keep every surviving seat in place. Only fill vacancies and close
    // holes at the end. A request arriving never sorts a desk to the front.
    const old = new Map(this.rows.map((row, i) => [row.id, { row, i }]));
    const ids = new Set(rows.map(r => r.id));
    const seats = Array(rows.length).fill(null), incoming = [];
    let firstNew;
    for (const r of rows) {
      const former = old.get(r.id), was = former?.row;
      const unchanged = was && was.status === r.status && was.request === r.request;
      let since = unchanged ? was.since : now;
      if (r.status === 'waiting' && !unchanged) {
        const key = r.id + '/' + r.request;
        if (!this.seen.has(key)) {
          this.seen.add(key);
          if (this.seen.size > 256) this.seen.delete(this.seen.values().next().value);
          since = Math.min(now + 2000, Math.max(now, this.nextKnock));
          this.nextKnock = since + 250;
          firstNew ??= r.id;
        } else since = now - 3000;
      }
      const row = { ...r, since };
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
    if (!waits.length) this.nextKnock = 0;
    this.multi = rows.length > 1 || (this.multi && rows.length === 1 && finished(rows[0]));
  }

  get index() { return this.rows.findIndex(r => r.id === this.focus); }
  get start() { return Math.floor(Math.max(0, this.index) / pageSize) * pageSize; }
  get page() { return this.rows.slice(this.start, this.start + pageSize); }
  get visibleRows() { return this.pinned == null ? this.page : [this.rows[this.index]]; }
  get otherRequest() { return this.rows.find(r => r.id !== this.pinned && r.status === 'waiting'); }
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

// This is one result, with two poses. Neither advances the turn or adds
// an alert. The clock starts on the first snapshot with that outcome.
export function deskPhase(row, now, reduced) {
  if (row.status !== 'done') return row.status;
  return reduced || now - row.since >= 2200 ? 'tea' : 'celebrate';
}

export function pose(row, now, i, reduced) {
  const age = now - row.since;
  if (row.status === 'failed') return 64;
  if (row.status === 'stopped') return 65;
  if (row.status === 'done') return deskPhase(row, now, reduced) === 'tea'
    ? 66 : 52 + Math.min(11, Math.floor(Math.max(0, age) / 80));
  if (row.status === 'waiting') {
    if (reduced) return 51;
    if (age >= 480) return 32 + Math.min(19, Math.floor((age - 480) / 60));
  }
  return (Math.floor(reduced ? 0 : now / 80) + i * 7) % 32;
}

// A local rehearsal with no real row IDs or interactions with the link.
export function examples(n, elapsed) {
  return previews.slice(0, n).map(([shortName, title], i) => {
    let status = 'working';
    if (elapsed >= 850 && i === 1 || elapsed >= 1750 && i === 3) status = 'waiting';
    if (elapsed >= 3500 && i === 0 || elapsed >= 4100 && i === 4) status = 'done';
    if (elapsed >= 5000 && i === 7) status = 'failed';
    return { id: -(i + 1), shortName, title, status, client: i % 2 ? 'claude' : 'codex',
      kind: i === 1 ? 'question' : 'plan', request: status === 'waiting' ? i + 1 : 0 };
  });
}

function inside(x, y, r) {
  return x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;
}

// Only the Mac knows the actual glyph widths. Keep a joined emoji, a
// character with its marks, or a Hangul syllable intact at a line break.
const graphemes = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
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

function requestBubble(g, x, y, side) {
  g.save();
  g.translate(x, y); g.scale(side / 32, side / 32);
  g.fillStyle = colors.waiting;
  g.beginPath(); g.roundRect(-16, 0, 32, 28, 8); g.fill();
  g.beginPath(); g.moveTo(-9, 25); g.lineTo(-13, 35); g.lineTo(3, 25); g.fill();
  g.fillStyle = '#2b2105';
  g.beginPath(); g.roundRect(-3, 4, 6, 12, 2.5); g.fill();
  oval(g, 0, 21.5, 3, 3, '#2b2105');
  g.restore();
}

export class CrewWindow {
  live = new Desks();
  demo = null;
  visible = false;
  enabled = true;
  backlight = 255;
  stateAt = -Infinity;
  lastReport = '';

  constructor(ctx, say) {
    this.ctx = ctx;
    this.say = say;
    this.reduced = matchMedia('(prefers-reduced-motion: reduce)');
    this.art = new Image();
    this.art.onerror = () => say({ log: 'Thread artwork unavailable. Using single view.' });
    this.art.src = './crew.png';
  }

  get desks() { return this.demo?.desks ?? this.live; }
  light() {
    const brightness = this.demo && this.visible ? 255 : this.backlight;
    this.ctx.canvas.style.filter = brightness < 255 ? 'brightness(' + brightness / 255 + ')' : '';
  }

  state(line) {
    if (!line.includes('"state"')) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.t !== 'state') return;
    this.stateAt = performance.now();
    this.suspended = !!msg.list || msg.base === 'asleep' || (!!msg.attn && !msg.attn.id);
    // Never cover an actual result card, show or request with a solo break.
    this.canRestAlone = msg.base === 'idle' && !msg.busy && !msg.attn && !msg.card && !msg.show && !msg.pic;
    this.quietMotion = !!msg.when?.includes('oncall');
    if (msg.attn) this.demo = null;
  }

  event(line) {
    if (!line.includes('talk_')) return;
    let msg;
    try { msg = JSON.parse(line); } catch { return; }
    if (msg.kind === 'talk_on') this.listening = true;
    if (msg.kind === 'talk_off') this.listening = false;
  }

  update(snapshot, enabled) {
    this.enabled = enabled;
    this.live.apply(snapshot?.rows ?? [], performance.now());
    if (!enabled) this.live.pinned = null;
    if (!enabled || (!this.demo && this.live.rows.length < 2)) this.lastTap = null;
    if (!enabled || snapshot?.waiting) this.demo = null;
  }

  preview(count) {
    this.lastTap = null;
    this.demo = [1, 5, 9].includes(count) && this.enabled && !this.live.rows.some(r => r.status === 'waiting')
      ? { count, desks: new Desks(), start: performance.now(), phase: -1 } : null;
  }

  draw() {
    const now = performance.now();
    if (this.demo) {
      const elapsed = now - this.demo.start;
      const phase = [850, 1750, 3500, 4100, 5000].filter(t => elapsed >= t).length;
      if (elapsed >= 30000) this.demo = null;
      else if (this.demo.phase !== phase) {
        this.demo.phase = phase;
        this.demo.desks.apply(examples(this.demo.count, elapsed), now);
      }
    }
    const desks = this.desks;
    const soloDone = desks.rows.length === 1 && desks.rows[0].status === 'done';
    const live = !this.suspended && now - this.stateAt < 22000 && (soloDone ? this.canRestAlone : desks.multi);
    const shown = this.enabled && !this.listening && this.art.naturalWidth > 0 &&
      (this.demo || live);
    if (this.visible !== !!shown) { this.visible = !!shown; this.light(); }
    if (!this.visible) {
      this.lastTap = this.down = this.zoom = null;
      this.lastReport = '';
      return false;
    }
    const page = desks.visibleRows, start = desks.start, pinned = desks.pinned != null;
    const selected = desks.rows[desks.index];
    const fleet = !pinned && desks.rows.length > 1;
    const boxes = layout(page.length), g = this.ctx;
    const reduced = this.reduced.matches || this.quietMotion;
    const count = status => desks.rows.filter(r => r.status === status).length;
    const working = count('working'), waiting = count('waiting'), done = count('done');
    const breaks = page.filter(row => deskPhase(row, now, reduced) === 'tea').length;
    const report = (this.demo ? 'preview' : 'live') + ' total=' + desks.rows.length + ' working=' + working +
      ' waiting=' + waiting + ' done=' + done + ' failed=' + count('failed') + ' stopped=' + count('stopped') +
      ' tea=' + breaks + (pinned ? ' focus=' + (this.demo ? desks.pinned : 'on') : '');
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
    if (pinned) {
      const others = waiting - Number(selected.status === 'waiting');
      const label = others ? (others === 1 ? '1 other needs you' : others + ' others need you') + ' ›' :
        this.demo ? 'Preview · Live ›' : (desks.index + 1) + ' of ' + desks.rows.length;
      text('‹ Fleet · ' + desks.rows.length, 141, 24, 22, '#eff6fd', 126);
      text(label, 315, 24, 22, others ? colors.waiting : '#c8ced6', 208);
    } else if (this.demo) {
      text('Preview   ·   Tap for live threads', 251, 24, 22, '#c8ced6', 370);
    } else {
      const bandwidth = paged ? 286 : 370;
      if (parts.length > 3) parts.splice(2, 3, [desks.rows.length - working - waiting, 'ended', '#e4e0da']);
      g.font = font(22);
      const lengths = parts.map(([n, label]) => g.measureText(n + ' ' + label).width + 20);
      const total = lengths.reduce((a, b) => a + b, 0), factor = Math.min(1, bandwidth / total);
      let x = (paged ? 209 : 251) - total * factor / 2;
      parts.forEach(([n, label, color], j) => {
        const w = lengths[j] * factor;
        text(n + ' ' + label, x + w / 2, 24, 22, color, w - 10);
        x += w;
      });
      if (paged) text((start / 9 + 1) + ' / ' + Math.ceil(desks.rows.length / 9) + '  ›', 395, 24, 22, '#c0eaf9', 80);
    }
    const labelSize = pinned ? 27 : page.length <= 2 ? 25 : 22;
    // The pose changes every frame. Measure text only when the roster or
    // selection changes. Desks.apply replaces the row objects on rename.
    if (this.copy?.selected !== selected || this.copy.pinned !== pinned) {
      const measure = s => g.measureText(s).width;
      g.font = font(labelSize);
      // Reserve checkmark space consistently so a change of state
      // never changes which two short names look alike.
      const names = captions(page, boxes[0].w - 40, measure);
      g.font = font(22);
      const lines = titleLines(selected.title || selected.shortName || selected.client, 328, measure);
      g.font = font(labelSize);
      const widths = new Map([...names].map(([id, name]) => [id, g.measureText(name).width]));
      this.copy = { selected, pinned, names, widths, lines };
    }
    // Move the same pose between its seat and the full panel. The clock
    // for a knock or tea break keeps running through the transition.
    const zoom = this.zoom;
    const progress = zoom ? Math.min(1, (now - zoom.at) / 190) : 1;
    if (!zoom || reduced || progress >= 1 || zoom.desks !== desks || zoom.id !== selected.id ||
        zoom.pinned !== pinned || zoom.count !== desks.rows.length) this.zoom = null;
    page.forEach((row, i) => {
      const focused = row.id === desks.focus;
      const box = boxes[i];
      if (focused && this.zoom) {
        const f = (1 - progress) ** 3;
        for (const key of ['x', 'y', 'w', 'h']) box[key] += (zoom.from[key] - box[key]) * f;
      }
      const {x, y, w, h} = box;
      const color = colors[row.status], waiting = row.status === 'waiting', done = row.status === 'done';
      const phase = deskPhase(row, now, reduced);
      const age = now - row.since;
      const lift = waiting && !reduced ? Math.max(0, Math.min(1, (age - 230) / 420, (1730 - age) / 430)) : 0;
      const size = .94 + (waiting ? .04 : 0) + .14 * lift;
      const band = labelSize + 6, artH = h - band;
      const sw = Math.min(w + 6, Math.min(w, artH * 220 / 134) * size), sh = sw * 134 / 220;
      // Grow the knock upwards from the desk. The label stays still.
      const cx = x + w / 2, bottom = y + artH;
      if (focused || waiting || row.status === 'failed') {
        const glow = g.createRadialGradient(cx, bottom - sh * .19, 0, cx, bottom - sh * .19, sw * .49);
        glow.addColorStop(0, color + (waiting ? '57' : '24')); glow.addColorStop(1, color + '00');
        g.fillStyle = glow; g.fillRect(x, y, w, h);
      }
      const frame = pose(row, now, pinned ? desks.index - start : i, reduced);
      const sign = phase === 'celebrate', rest = phase === 'tea';
      // Use the same space for both props and pose at every desk size.
      g.save();
      g.translate(cx - sw / 2, bottom - sh); g.scale(sw / 220, sw / 220);
      g.globalCompositeOperation = 'screen';
      g.drawImage(this.art, frame % 8 * 220, Math.floor(frame / 8) * 134, 220, 134,
        rest ? -12 : sign ? 25 : 0, 0, sign ? 170 : 220, sign ? 103 : 134);
      g.globalCompositeOperation = 'source-over';
      if (rest) tea(g, reduced ? 0 : age);
      if (sign) doneSign(g, age);
      g.restore();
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
      if (focused && fleet) {
        g.fillStyle = '#ffffff';
        g.beginPath(); g.moveTo(left - 2, baseline); g.lineTo(left - 10, baseline - 6);
        g.lineTo(left - 10, baseline + 6); g.fill();
      }
      if (waiting) {
        const side = Math.min(50, Math.max(30, sh * .36));
        requestBubble(g, cx + Math.min(w / 2 - side / 2, sw * .36), Math.max(y, bottom - sh), side);
      }
      const mark = { failed: '×', stopped: '■' }[row.status];
      if (mark) {
        const right = x + w - 21;
        pill(right - 14, y + 4, 28, 28, color);
        text(mark, right, y + 18, 22, '#07161f', 24);
      }
    });
    g.fillStyle = '#35404a'; g.fillRect(33, 314, 436, 2);
    const lines = this.copy.lines;
    lines.forEach((line, i) => text(line, 251, lines.length === 1 ? 344 : 332 + i * 24, 22, '#eff6fd', 328));
    const status = selected.status === 'waiting' ? kinds[selected.kind] ?? actions.waiting :
      deskPhase(selected, now, reduced) === 'tea' ? 'Done · Tea break' : actions[selected.status];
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
    if (x < 0 || y < 0 || x > 502 || y > 410) return null;
    if (d.rows.length === 1 && !this.demo) return 'open/' + d.focus;
    if (d.pinned != null && y < 44) {
      if (x < 208) return 'fleet';
      const other = d.otherRequest;
      return other ? 'wait/' + other.id : this.demo ? 'live' : null;
    }
    if (y < 44) return this.demo ? 'live' : d.rows.length > 9 && x > 352 ? 'page' : null;
    if (d.pinned == null && d.rows.length > 1 && y >= 365 && x >= 290 && x < 417) return 'focus/' + d.focus;
    if (y >= 314) return x < 85 ? 'prev' : x > 417 ? 'next' : this.demo ? null : 'open/' + d.focus;
    const i = layout(rows.length).findIndex(rect => inside(x, y, rect));
    return i < 0 ? null : rows[i].id;
  }

  touch(x, y) {
    this.down ??= { x, y, target: this.hit(x, y), desks: this.desks };
    this.down.end = { x, y };
    if (Math.hypot(this.down.x - x, this.down.y - y) > 26) this.down.dragged = true;
  }

  toggleZoom() {
    const d = this.desks;
    if (d.rows.length < 2) return;
    const rows = d.visibleRows;
    const from = layout(rows.length)[rows.findIndex(row => row.id === d.focus)];
    d.pinned = d.pinned == null ? d.focus : null;
    this.zoom = { at: performance.now(), desks: d, id: d.focus, count: d.rows.length, pinned: d.pinned != null, from };
  }

  release(clicks) {
    const press = this.down, last = this.lastTap;
    this.down = this.lastTap = null;
    if (!press || !this.visible || this.desks !== press.desks) return;
    const { x, y } = press.end, d = this.desks;
    if (Math.abs(press.x - x) > 65 && Math.abs(press.y - y) < 55) {
      const by = Math.sign(press.x - x);
      if (d.pinned == null && d.rows.length > pageSize) d.nextPage(by);
      else d.step(by);
      return;
    }
    if (press.dragged) return;
    const target = this.hit(x, y);
    if (target == null || target !== press.target) return;
    if (target === 'live') this.demo = null;
    else if (target === 'page') d.nextPage(1);
    else if (target === 'prev') d.step(-1);
    else if (target === 'next') d.step(1);
    else if (target === 'focus/' + d.focus || target === 'fleet') this.toggleZoom();
    else if (typeof target === 'number') {
      d.focus = target;
      // Select immediately. Respect the Mac's double-click speed when
      // supplied, and require both taps to land on the same session.
      const now = performance.now();
      const twice = clicks == null ? last && now - last.at < 460 && Math.hypot(x - last.x, y - last.y) <= 26
                                   : clicks > 0 && clicks % 2 === 0;
      if (twice && last?.desks === d && last.id === target)
        this.toggleZoom();
      else this.lastTap = { desks: d, id: target, at: now, x, y };
    } else if (target.startsWith('wait/')) {
      d.pinned = null;
      d.focus = Number(target.slice(5));
    } else if (!this.demo && d.focus > 0 && target === 'open/' + d.focus)
      this.say({ line: JSON.stringify({ t: 'ev', kind: 'drawer', did: 'pick', data: { id: d.focus } }) });
  }
}
