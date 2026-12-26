// One live Boop in more than one of the Mac app's windows
// (simulator/README.md, "One Boop in every window"). A page runs a board;
// this hands the app the board's picture, frame by frame, for its other
// windows to show (app/Boop/BoardPage.swift takes it).

import { CANVAS, timer } from './boop-simulator.js';

/// The app's end: a page's picture goes to it as a request to the page's
/// own scheme, which carries bytes and nothing leaves the Mac.
const toApp = (frame, alone) => fetch('frame', {
  method: 'POST', body: frame.data, headers: { 'X-Frame': `${frame.width} ${frame.height} ${alone ? 1 : 0}` },
});

/// A pixel dimmer than this is glass; how far in from the glass an edge is
/// soft, in pixels, and how far round it the thing itself is looked for.
const LIT = 34, SOFT = 3, ROUND = 2;
/// A mark at most this wide, in pixels, and dimmer than this, is a fading stroke.
const THIN = 6, FAINT = 200;
/// A glow on the glass, round something to touch or a gold floor, is dimmer than
/// GLOW, and turns whole from CLEAR up to it, so where it meets the gold shows no step.
const GLOW = 150, CLEAR = 90;
/// How `mark` says a pixel is an edge's: this, and one more for each further in. Glass is 1, light on it 2.
const LIGHT = 2, EDGE = 3;
/// The rows Boop itself is drawn in: under the top line, over the lane.
const ROWS = [52, 328];
// What a cut works in, kept from one picture to the next: each pixel's
// light, whether it has been reached, and the ones reached, in order.
let light = new Uint8Array(0), mark = new Uint8Array(0), queue = new Int32Array(0), amber = new Int32Array(0), smooth = new Uint8ClampedArray(0);

/// Boop cut free of the board's black glass, so it can stand on anything:
/// a copy of `frame`, its colours multiplied by their alpha, with nothing
/// outside `rows`. The glass is all the dark that can be reached from the
/// picture's edges, round corners too, so the dark of an eye or a mouth
/// stays. A lit edge fades to black on the glass; here it fades to clear, so
/// nothing carries a dark rim onto light paper. And it's smoothed: the
/// panel's edge is one pixel soft, which beside the Mac's own shapes shows
/// as steps. Off the edge every pixel is the board's.
export function cutFree({ data: from, width: w, height: h }, rows = [0, h]) {
  const data = new Uint8ClampedArray(from), n = w * h;
  data.fill(0, 0, rows[0] * w * 4).fill(0, rows[1] * w * 4);
  if (mark.length !== n) light = new Uint8Array(n), mark = new Uint8Array(n), queue = new Int32Array(n), amber = new Int32Array(n), smooth = new Uint8ClampedArray(n * 4);
  let ambers = 0;
  for (let i = 0, at = 0; i < n; i++, at += 4) {
    const r = data[at], g = data[at + 1], b = data[at + 2];
    light[i] = r > g ? (r > b ? r : b) : g > b ? g : b;
    if (r > g && g > b && r >= LIT && r < GLOW) amber[ambers++] = i;
  }
  mark.fill(0);
  let end = 0;
  // Reaches the pixels beside `i` that are dimmer than `under`.
  const reach = (i, under) => { if (!mark[i] && light[i] < under) mark[i] = 1, queue[end++] = i; };
  const beside = (i, under) => {
    const x = i % w;
    if (x > 0) reach(i - 1, under);
    if (x < w - 1) reach(i + 1, under);
    if (i >= w) reach(i - w, under);
    if (i < n - w) reach(i + w, under);
  };
  // Most glass is in a straight line from a side. The rest is round a corner.
  for (let row = 0; row < n; row += w) {
    let a = row, b = row + w - 1;
    while (a <= b && light[a] < LIT) mark[a++] = 1;
    while (b > a && light[b] < LIT) mark[b--] = 1;
  }
  const touches = i => mark[i - 1] || mark[i + 1] || mark[i - w] || mark[i + w];
  for (let i = 0; i < n; i++) if (!mark[i] && light[i] < LIT && (touches(i) || i < w || i >= n - w)) reach(i, LIT);
  for (let at = 0; at < end; at++) beside(queue[at], LIT);
  // An amber glow out over the glass is light too, as far as it reaches.
  end = 0;
  const glows = i => {
    const at = i * 4, r = data[at], g = data[at + 1];
    if (!mark[i] && r < GLOW && r > g && g > data[at + 2] && g * 1.8 > r) mark[i] = LIGHT, queue[end++] = i;
  };
  for (let k = 0; k < ambers; k++) {
    const i = amber[k];
    if (i >= w && i < n - w && (mark[i - 1] === 1 || mark[i + 1] === 1 || mark[i - w] === 1 || mark[i + w] === 1)) glows(i);
  }
  for (let at = 0; at < end; at++) {
    const i = queue[at];
    if (i > w && i < n - w) glows(i - 1), glows(i + 1), glows(i - w), glows(i + w);
  }
  // The glass keeps its own faint light, over nothing.
  end = 0;
  for (let i = 0; i < n; i++) {
    if (mark[i] === 1 || mark[i] === LIGHT) data[i * 4 + 3] = light[i] + Math.max(0, light[i] - CLEAR) * (255 - GLOW) / (GLOW - CLEAR);
    else if (!mark[i] && (mark[i - 1] === 1 || mark[i + 1] === 1 || mark[i - w] === 1 || mark[i + w] === 1)) mark[i] = EDGE, queue[end++] = i;
  }
  // An edge is as strong as its light is beside the brightest round it. The
  // dark behind a brighter rim is whole: what's under Boop never shows there.
  const first = end;
  // A stroke fades on the glass by getting darker, and here by getting
  // clearer: glass on both sides of it, some way across.
  const thin = (i, x, y) => {
    if (x < THIN || x >= w - THIN || y < THIN || y >= h - THIN) return false;
    for (const by of [1, w, w + 1, w - 1]) {
      let across = 1;
      for (let o = i + by; across <= THIN && mark[o] !== 1; o += by) across++;
      for (let o = i - by; across <= THIN && mark[o] !== 1; o -= by) across++;
      if (across <= THIN) return true;
    }
    return false;
  };
  for (let step = 1, at = 0; step < SOFT; step++) {
    for (const to = end; at < to; at++) beside(queue[at], 256);
    for (let in_ = at; in_ < end; in_++) mark[queue[in_]] = EDGE + step;
  }
  for (let at = 0; at < end; at++) {
    const i = queue[at], x = i % w, y = (i - x) / w;
    if (light[i] < FAINT && thin(i, x, y)) { data[i * 4 + 3] = light[i]; continue; }
    if (at >= first) {
      const behind = o => mark[o] >= EDGE && mark[o] < mark[i] && (light[o] >= light[i] || data[o * 4 + 3] === 255);
      if (behind(i - 1) || behind(i + 1) || behind(i - w) || behind(i + w)) { data[i * 4 + 3] = 255; continue; }
    }
    let peak = 1;
    for (let v = Math.max(0, y - ROUND); v <= Math.min(h - 1, y + ROUND); v++)
      for (let u = Math.max(0, x - ROUND); u <= Math.min(w - 1, x + ROUND); u++) if (light[v * w + u] > peak) peak = light[v * w + u];
    data[i * 4 + 3] = Math.ceil(light[i] * 255 / peak);
  }
  // The edge and the glass it touches, each pixel with some of the eight round it.
  for (let at = 0, to = end; at < to; at++) {
    const i = queue[at];
    if (mark[i] !== EDGE || i < w || i >= n - w) continue;
    for (const beside of [i - w - 1, i - w, i - w + 1, i - 1, i + 1, i + w - 1, i + w, i + w + 1]) if (mark[beside] === 1 && data[beside * 4 + 3] < LIT) mark[beside] = LIGHT, queue[end++] = beside;
  }
  for (let at = 0; at < end; at++) {
    const i = queue[at], x = i % w;
    if (x < 1 || x > w - 2 || i < w || i >= n - w) { for (let c = 0; c < 4; c++) smooth[at * 4 + c] = data[i * 4 + c]; continue; }
    for (let c = i * 4, to = at * 4, up = w * 4, all = c + 4; c < all; c++, to++)
      smooth[to] = (4 * data[c] + 2 * (data[c - 4] + data[c + 4] + data[c - up] + data[c + up])
        + data[c - up - 4] + data[c - up + 4] + data[c + up - 4] + data[c + up + 4]) / 16;
  }
  for (let at = 0; at < end; at++) for (let c = 0; c < 4; c++) data[queue[at] * 4 + c] = smooth[at * 4 + c];
  return { data, width: w, height: h };
}

/// A board's picture, handed to the app while it's shared: the one it has
/// now at once, then each it draws. While two are on their way the next
/// ones are skipped, but never the last. With `free`, Boop is cut free of
/// the glass (`cutFree`) while it's all there is on the screen.
export class Picture {
  #board; #post; #free; #on = false; #sending = 0; #late = false;

  constructor(board, post = toApp, free = false) {
    this.#board = board;
    this.#post = post;
    this.#free = free;
    board.addEventListener('frame', () => { if (this.#on) this.send(); });
  }

  share(on) {
    this.#on = !!on;
    if (on) this.send();
  }

  /// The picture the board has now, once, shared or not.
  async send() {
    if (!this.#board.frame) return;
    if (this.#sending > 1) return void (this.#late = true);
    this.#sending++;
    const { frame, alone, bare } = this.#board;
    const picture = this.#free && alone ? cutFree(frame, bare ? undefined : ROWS) : frame;
    try { await this.#post(picture, alone); } catch { /* the next one goes */ }
    this.#sending--;
    if (this.#late) {
      this.#late = false;
      if (this.#on) this.send();
    }
  }
}

/// The time a board reads while a display's refreshes run its passes: the
/// latest refresh's, not the moment something happens to run. The board
/// draws once 16 ms have gone since its last frame (kFrameMs), and at
/// 60 Hz a pass run a little early after one a little late would read
/// 15.9 and show the last frame again. A display refreshing more often
/// (WebKit asks 72 times a second on a 144 Hz one) would have it draw
/// every other refresh, 36 a second, so there the refresh's time goes to
/// the nearest 60th. With no pass in the last 50 ms it reads the time, and
/// it never reads earlier than it has before.
const BOARD_FRAME_MS = 16, SIXTIETH = 1000 / 60, PASS_HOLDS_MS = 50;
export function refreshClock() {
  const real = performance.now.bind(performance);
  let pass = null, passAt = 0, read = 0, last = null, between = SIXTIETH;
  performance.now = () => {
    const now = real();
    return (read = Math.max(read, pass !== null && now - passAt < PASS_HOLDS_MS ? pass : now));
  };
  return {
    refresh(at) {
      if (last !== null && at - last < 100) between = 0.8 * between + 0.2 * (at - last);  // longer is a pause
      last = at;
      pass = between >= BOARD_FRAME_MS ? at : Math.round(at / SIXTIETH) * SIXTIETH;
      passAt = real();
    },
    stop() { pass = null; },
  };
}

// A new quiet board shows its first `state` this long on a frozen clock,
// as a scenario's shot waits, so it starts settled in it; then it runs.
const SETTLE_MS = 1504;
// A finger on the dome above the nose (a boop on it is a gesture), and
// BOOT, each held as long as a tap.
const FINGER = '{"t":"dbg.touch","x":160,"y":100,"ms":100}', BOOT = '{"t":"dbg.press","ms":100}';

// What a board says of a touch, and how long after it lets go it has said it.
const FELT = /^\{"t":"ev","kind":"(tap|gesture|invite)"/, LET_GO_MS = 300;

/// From one pass to the next, in ms, of a board that lives here (`live`)
/// and isn't shown: a board's own pace while it plays or sounds, and a slow
/// one while it only waits, which costs next to nothing.
const PLAYS_MS = 33, WAITS_MS = 250;
/// A `do` that never says it ended isn't waited for longer than this.
const DO_MOST_MS = 30_000;

/// Boop in the app's windows when it isn't in a window of its own. It
/// draws only while it's shown, and is one of two things:
///
/// - A mirror, while Boop lives on a real board, and in onboarding before
///   it lives anywhere. It hears what the board is sent and takes the taps
///   it's told of, and is silent: all it says that leaves the page is what
///   it made of your own mouse (`touched`).
/// - Boop's body itself, while there's no board (`live`): it's plugged into
///   the app, all it says goes there (`said`), and it's heard, with the
///   voice's card in (`voice`).
export class QuietBoard {
  #board; #picture; #clock; #free; #said = []; #state = ''; #shown = false; #still = false; #loop = 0;
  #touched; #handUntil = 0; #felt = 0;
  #tell; #voice; #card = false; #lives = false; #timer = null; #passed = 0; #playing = new Map();

  /// `free`: Boop and what it's at alone, cut free of the glass, for a
  /// window that stands it on a scene of its own.
  constructor(board, { post, clock = refreshClock(), free = false, touched = () => {}, said = () => {}, voice = async () => null } = {}) {
    this.#board = board;
    this.#free = free;
    this.#picture = new Picture(board, post, free);
    this.#clock = clock;
    this.#touched = touched;
    this.#tell = said;
    this.#voice = voice;
    board.addEventListener('line', e => {
      this.#said = [...this.#said.slice(-20), e.detail];
      if (this.#lives) {
        const ended = /^\{"t":"ev","kind":"ended".*?"id":(\d+)/.exec(e.detail);
        if (ended) this.#playing.delete(+ended[1]);
        return this.#tell(e.detail);
      }
      if (performance.now() < this.#handUntil && FELT.test(e.detail)) this.#touched(e.detail);
    });
  }

  /// A message a board got, as its link sent it. The board powers on at
  /// the first, settled in the state it has by then.
  send(line) {
    if (this.#still) return;
    const isState = line.startsWith('{"t":"state"');
    if (isState) this.#state = line;
    const plays = /^\{"t":"do","id":(\d+)/.exec(line);
    // Its body is elsewhere again, and speaks from now on.
    if (plays && !this.#lives) this.#quieten();
    if (!this.#board.on) {
      this.#power();
      if (isState) return;  // it's in already
    }
    this.#board.send(line);
    if (!this.#lives) return;
    if (plays) this.#playing.set(+plays[1], performance.now() + DO_MOST_MS);
    // Speech on its way, which it sounds from its first parts (`sounding`).
    if (line.startsWith('{"t":"stream"')) this.#playing.set('speech', performance.now() + 2000);
    this.#beat(true);
  }

  /// Boop's body from now on, plugged in and heard, or a mirror again. What
  /// it was saying then it says to its end, unless its new body starts to
  /// play (`send`).
  async live(on) {
    if (this.#still || this.#lives === !!on) return;
    this.#lives = !!on;
    this.#playing.clear();
    if (!on) return;
    if (!this.#card) {
      this.#card = true;
      const bytes = await this.#voice();
      if (bytes) this.#board.insertCard(new Uint8Array(bytes));  // none: a board with no card
    }
    if (!this.#lives) return;
    if (!this.#board.on) this.#power();
    await this.#board.unmute();
    if (!this.#lives) return this.#quieten();
    this.#timer ??= timer(() => { this.#beat(); this.#timer?.postMessage(this.#pace); });
    this.#timer.postMessage(0);
    // The card is read, so its hello names the voice.
    this.#beat(true);
  }

  // How soon it's looked at again: what plays, and what ends, is on time.
  get #pace() {
    const now = performance.now();
    for (const [id, until] of this.#playing) if (until < now) this.#playing.delete(id);
    return this.#playing.size || this.#board.sounding ? PLAYS_MS : WAITS_MS;
  }

  // A pass of a body the display's refreshes don't run, or run late (a
  // locked screen has none).
  #beat(now = false) {
    if (!this.#lives && !this.#board.sounding) return this.#quieten();
    if (!now && this.#shown && performance.now() - this.#passed < PLAYS_MS) return;
    this.#passed = performance.now();
    this.#board.drawNow();
  }

  #quieten() {
    if (!this.#timer) return;
    this.#timer.terminate();
    this.#timer = null;
    this.#board.mute();
  }

  /// A tap on the board: a finger on its screen, or BOOT.
  tap(button) {
    if (this.#still) return;
    if (!this.#board.on) this.#power();
    this.#debug(button ? BOOT : FINGER);
  }

  /// Your mouse, a finger on its panel, so far across and down it (0 to 1),
  /// until it's released. What the board makes of it goes to `touched`.
  touch(x, y) {
    if (this.#still || !this.#board.on) return;
    this.#handUntil = Infinity;
    this.#board.touch(x * CANVAS[0], y * CANVAS[1]);
  }
  release() {
    if (this.#handUntil !== Infinity) return;
    this.#handUntil = performance.now() + LET_GO_MS;
    this.#board.release();
  }

  /// A gesture the real board felt (`gesture`, by name), which this one
  /// plays as its own, and says nothing of.
  felt(gesture) {
    if (this.#still || !this.#board.on || !this.#state) return;
    this.#board.send(JSON.stringify({ ...JSON.parse(this.#state), touch: { n: ++this.#felt, as: gesture } }));
  }

  /// Shown again, it draws where it is now at once.
  shown(on) {
    const was = this.#shown;
    this.#shown = !!on;
    if (this.#shown && !was && this.#board.on && !this.#still) this.#board.drawNow();
    this.#picture.share(this.#shown);
    if (this.#shown && !this.#loop) this.#loop = requestAnimationFrame(at => this.#refresh(at));
  }

  /// It's Boop's body, and can be heard.
  get speaks() { return this.#lives && this.#board.audible; }

  get passing() { return this.#still ? null : this.#board.passing; }

  /// A new board on a frozen clock in the state `line` says, drawn once as
  /// a scenario's shot draws it, and what it says it shows.
  async snapshot(line) {
    this.#still = true;
    this.#state = line;
    this.#power();
    await this.#picture.send();
    const { screen, base, act, mood } = this.state();
    return { screen, base, act, mood };
  }

  /// What the board says it shows (its dbg.state).
  state() {
    this.#said = [];
    this.#debug('{"t":"dbg.state"}');
    return JSON.parse(this.#said.find(l => l.startsWith('{"t":"dbg.state"')) ?? '{}');
  }

  #power() {
    const say = `${this.#state && this.#state + '\n'}{"t":"dbg.clock","freeze":${SETTLE_MS}}\n`;
    this.#board.power(true, { manual: true, frozen: true, bare: this.#free, say });
    if (this.#still) return;
    this.#debug('{"t":"dbg.clock","run":true}');
    if (!this.#shown) this.#picture.send();  // its first picture, there before it's shown
  }

  // A dbg.* line ends the board's batch, so it has a pass at once.
  #debug(line) {
    this.#board.send(line);
    this.#board.drawNow();
  }

  #refresh(at) {
    this.#loop = 0;
    if (!this.#shown || this.#still) return this.#clock.stop();
    this.#clock.refresh(at);
    this.#passed = performance.now();
    this.#board.drawNow();
    this.#loop = requestAnimationFrame(next => this.#refresh(next));
  }
}
