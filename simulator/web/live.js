// One live Boop in more than one of the Mac app's windows
// (simulator/README.md, "One Boop in every window"). A page runs a board;
// this hands the app the board's picture, frame by frame, for its other
// windows to show (app/Boop/BoardPage.swift takes it).

/// The app's end: a page's picture goes to it as a request to the page's
/// own scheme, which carries bytes and nothing leaves the Mac.
const toApp = (frame, alone) => fetch('frame', {
  method: 'POST', body: frame.data, headers: { 'X-Frame': `${frame.width} ${frame.height} ${alone ? 1 : 0}` },
});

/// A board's picture, handed to the app while it's shared: the one it has
/// now at once, then each it draws. While two are on their way the next
/// ones are skipped, but never the last.
export class Picture {
  #board; #post; #on = false; #sending = 0; #late = false;

  constructor(board, post = toApp) {
    this.#board = board;
    this.#post = post;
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
    try { await this.#post(this.#board.frame, this.#board.alone); } catch { /* the next one goes */ }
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

/// A board with no body: Boop in the app's windows when it lives on a real
/// board, and in onboarding before it lives anywhere. It hears what it's
/// sent and takes the taps it's told of, draws only while it's shown, and
/// is never heard: it has no card, its page is never unmuted, and nothing
/// it says leaves the page.
export class QuietBoard {
  #board; #picture; #clock; #said = []; #state = ''; #shown = false; #still = false; #loop = 0;

  constructor(board, { post, clock = refreshClock() } = {}) {
    this.#board = board;
    this.#picture = new Picture(board, post);
    this.#clock = clock;
    board.addEventListener('line', e => { this.#said = [...this.#said.slice(-20), e.detail]; });
  }

  /// A message a board got, as its link sent it. The board powers on at
  /// the first, settled in the state it has by then.
  send(line) {
    if (this.#still) return;
    const isState = line.startsWith('{"t":"state"');
    if (isState) this.#state = line;
    if (!this.#board.on) {
      this.#power();
      if (isState) return;  // it's in already
    }
    this.#board.send(line);
  }

  /// A tap on the board: a finger on its screen, or BOOT.
  tap(button) {
    if (this.#still) return;
    if (!this.#board.on) this.#power();
    this.#debug(button ? BOOT : FINGER);
  }

  /// Shown again, it draws where it is now at once.
  shown(on) {
    const was = this.#shown;
    this.#shown = !!on;
    if (this.#shown && !was && this.#board.on && !this.#still) this.#board.drawNow();
    this.#picture.share(this.#shown);
    if (this.#shown && !this.#loop) this.#loop = requestAnimationFrame(at => this.#refresh(at));
  }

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
    this.#board.power(true, { manual: true, frozen: true, say });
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
    this.#board.drawNow();
    this.#loop = requestAnimationFrame(next => this.#refresh(next));
  }
}
