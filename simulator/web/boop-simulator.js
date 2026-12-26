// Boop Simulator in a page (simulator/README.md): the board's firmware,
// built to WebAssembly, with this script as its screen, finger, BOOT
// button, speaker, motion sensor and card.
//
//   <script type="module" src="boop-simulator.js"></script>
//   <boop-simulator></boop-simulator>
//
// Nothing here draws on the screen: every pixel there is the firmware's.
// And nothing here knows what the board's lines mean: they pass through.

const CHUNK = 512;       // app::Sound::kChunk
const OUT_RATE = 22050;  // voice::kOutRate
export const CANVAS = [320, 240];  // a touch is in the canvas's pixels, which the board scales to its panel
const PANEL = [502, 410];  // the AMOLED's panel, until the first frame says
/// A shake, as the motion sensor reads it: each reading in mg, held so many
/// ms, in the shapes the board knows (firmware/src/app/motion_gesture.h).
export const SHAKE = [[1700, 60], [300, 60], [1700, 60], [300, 60], [1700, 60], [300, 60], [1000, 0]];
/// Flat and still on the desk, its z; the lift that begins a pick-up, which
/// the hand's own unsteadiness then keeps up (Hand); and a thump: one jolt,
/// held past one of the board's motion readings (every 20 ms) and over
/// well within the 80 ms it allows a jolt (motion_gesture.h), even when
/// the page's loop runs late.
const FLAT = 1000;
const LIFT = [1250, 300];
const THUMP = [[1500, 20], [1000, 0]];
/// A tap, in the canvas's pixels: on the dome above the nose, since only a
/// tap on the body pokes, the body sits lower at work, and a boop on the
/// nose is a gesture.
export const TAP = [CANVAS[0] / 2, 100];
/// A stroke, a finger's path across the face, a point every 60 ms: far
/// enough and slow enough to be one (firmware/src/app/touch_gesture.h).
export const STROKE = [[90, 160], ...Array.from({ length: 10 }, (_, i) => [104 + 14 * i, 160])];
/// A tickle: a finger wiggling in one spot.
export const TICKLE = Array.from({ length: 14 }, (_, i) => [160 + (i % 2 ? 8 : -8), 100 + (i % 3) * 4]);
/// How often a page keeping a board company says its `state` again, as the
/// app does every 10 s, so the board never takes its Mac for gone.
export const HEARTBEAT_MS = 8000;
// The build's WebAssembly, fetched and compiled once for every board that runs it.
let compiled = null;
// A timer of a worker's own, which answers each message after the ms it names (Board.awake).
let ticker = null;
/// A worker to ask, in ms, for the next of its messages: a hidden page's own timers come once a second.
export function timer(then) {
  ticker ??= URL.createObjectURL(new Blob(['onmessage = e => setTimeout(() => postMessage(0), e.data)'], { type: 'text/javascript' }));
  const worker = new Worker(ticker);
  worker.onmessage = then;
  return worker;
}

/// One simulated board: the core, switched on and off, with its USB as
/// lines in and out. A page can have several. It fires `power` (on or
/// off), `frame` (an ImageData, the same one each time for a size),
/// `line` (each line the board says on USB) and `parts`
/// (`{backlight, amp, card}`, whenever one changes).
export class Board extends EventTarget {
  #core; #usb; #env; #input; #timer = 0; #ticker = null; #waits = [];
  #audio = null; #soundAt = 0; #muted = false; #live = false; #resting = false; #quiet = 0;

  // An optional local window sound, on this speaker's clock. The board
  // always has first use of each buffer, including the tail of a voice.
  backgroundSound = null;

  /// The picture the board last drew, for whoever shows it.
  frame = null;
  on = false;
  /// It draws Boop alone (`power`).
  bare = false;
  /// A hidden page's timers run once a second, and its board's loop with
  /// them: right for a tab nobody looks at. A board that's awake keeps its
  /// pace whether or not its page shows, on a worker's timer, which doesn't
  /// slow: Boop's body on the screen, which speaks behind a locked screen
  /// as a board on a desk does. Set before it's powered on.
  awake = false;
  /// From one pass of the board's loop to the next, in ms: its lines, its
  /// inputs and a frame when one is due, which is every 16 ms at the most
  /// (the firmware's kFrameMs). As often as a page's timers come, unless
  /// set, so the face is as smooth as a page can show it. Boop's body on
  /// the screen sets it to a board's own pace. Set before it's powered on.
  pace = 4;

  /// The staged pack's build, `boop-sim.js` (web/build.sh). In a page,
  /// its WebAssembly is compiled once for all its boards.
  static async make() {
    const { default: makeCore } = await import('./boop-sim.js');
    let options = {};
    if (typeof document !== 'undefined') {
      compiled ??= WebAssembly.compileStreaming(fetch(new URL('boop-sim.wasm', import.meta.url)))
        .catch(error => { compiled = null; throw error; });
      const module = await compiled;
      options = { instantiateWasm: (imports, receive) => { WebAssembly.instantiate(module, imports).then(receive); return {}; } };
    }
    const board = new Board();
    board.#core = await makeCore(options);
    board.#usb = board.#core.cwrap('sim_usb', null, ['string']);
    board.#env = board.#core.cwrap('sim_env', null, ['string', 'string']);
    board.#input = board.#core.cwrap('sim_input', null, ['string']);
    return board;
  }

  /// Power: on is a new boot with nothing remembered, as on a board, but
  /// for the card, which stays in its slot. `id` is the board's own id,
  /// its hello's, so boards side by side differ (`b00p-0000` without one).
  /// `frozen` starts its clock at 0, moved only by dbg.clock lines until
  /// one lets it run, for this power-on and every one after; `say` is the
  /// lines its first pass finds on its USB. `bare` draws Boop and what
  /// it's at alone, with no words, no agents and no light of theirs.
  power(on, { id, manual = false, frozen = false, bare = false, say = '' } = {}) {
    clearInterval(this.#timer);
    this.#ticker?.terminate();
    this.#ticker = null;
    this.#waits = [];
    if (on && id) this.#env('BOOP_SIM_ID', id);
    if (on && frozen) this.#env('BOOP_SIM_FROZEN', '1');
    if (on && bare) this.#env('BOOP_SIM_BARE', '1');
    this.#core._sim_power(on ? 1 : 0);
    if (on && say) this.#usb(say);
    this.on = !!on;
    this.manual = manual;
    this.bare = bare;
    this.frame = null;
    this.dispatchEvent(new CustomEvent('power', { detail: this.on }));
    if (!on) return;
    this.#soundAt = this.#clock();
    // A silent display driven by the primary screen needs no second
    // timer. Consume the power-on frame before its first state arrives.
    if (manual) return this.#pass();
    // The board's loop: its lines, a frame when it drew one, its sound.
    if (this.awake && typeof Worker !== 'undefined') {
      // Each pass asks for the next, so none waits behind a slow one: for
      // when it's due, so the pace holds however long a pass or the
      // timer took, and never for several at once to catch up.
      let due = performance.now() + this.pace;
      const next = this.#ticker = timer(() => {
        this.#pass();
        const now = performance.now();
        due = Math.max(due + this.pace, now);
        next.postMessage(due - now);
      });
      next.postMessage(this.pace);
    } else {
      this.#timer = setInterval(() => this.#pass(), this.pace);
    }
    this.#pass();
  }

  /// The host has supplied the state for this frame. Only a manually
  /// clocked display may ask for an extra pass.
  drawNow() {
    if (this.on && this.manual) this.#pass();
    return this.frame;
  }

  /// A line to the board's USB, as a host sends it: text, or an object as JSON.
  send(line) {
    if (this.on) this.#usb((typeof line === 'string' ? line : JSON.stringify(line)) + '\n');
  }

  /// What its face is doing to pass the time, by its name in the pack's
  /// mac/passing.tsv, or null; and whether Boop is all there is on its
  /// screen: no card in its hands, no list over it.
  get passing() {
    const at = this.on ? this.#core._sim_passing() : 0;
    return at ? this.#core.UTF8ToString(at) : null;
  }
  get alone() { return !!this.#core._sim_alone(); }

  /// The finger, in the canvas's 320×240, and the BOOT button. The board
  /// sees a press however soon it's let go.
  touch(x, y) { this.#say(`touch ${Math.round(x)} ${Math.round(y)}`); }
  release() { this.#say('release'); }
  boot(down) { this.#say(`boot ${down ? 1 : 0}`); }
  /// The motion sensor's reading in mg, held until the next: flat on the
  /// desk is 0 0 1000.
  motion(ax, ay, az) { this.#say(`motion ${ax} ${ay} ${az}`); }

  /// Does `then` at the start of the board's first pass `ms` or more from
  /// now, before the board looks at its inputs: so an input held `ms` is
  /// held that long as the board sees it, to within a pass, whatever the
  /// pace, in a hidden page too when it's awake. Never, if the board is
  /// powered off first.
  after(ms, then) { this.#waits.push({ at: performance.now() + ms, then }); }

  /// The card: a voice file's bytes go in, the card that came out goes
  /// back (no bytes), or it comes out.
  insertCard(bytes) {
    if (bytes) {
      // Its room first: making it may move the core's memory.
      const at = this.#core._sim_card(bytes.length);
      this.#core.HEAPU8.set(bytes, at);
    }
    this.#say('card in');
  }
  ejectCard() { this.#say('card out'); }

  /// Sound needs a click first, as every browser asks: call this from one.
  async unmute() {
    this.#muted = false;
    this.#audio ??= new AudioContext();
    await this.#audio.resume();
    this.#live = this.#audio.state === 'running';
    this.#resting = false, this.#quiet = 0;
    this.#soundAt = this.#clock();
  }
  mute() {
    this.#muted = true, this.#live = false;
    this.#audio?.suspend();
    this.#soundAt = this.#clock();
  }
  /// Its sound can be heard: the page's audio was let run, and isn't muted.
  /// A board that's silent rests its audio (`#sound`), and is audible still.
  get audible() { return this.#live && !this.#muted; }

  /// It makes a sound now, or did within the last second.
  get sounding() { return this.audible && !this.#resting; }

  #say(line) { if (this.on) this.#input(line); }
  #clock() { return this.audible && !this.#resting ? this.#audio.currentTime : performance.now() / 1000; }

  #pass() {
    const core = this.#core;
    if (this.#waits.length) {
      const now = performance.now(), due = this.#waits.filter(w => w.at <= now);
      this.#waits = this.#waits.filter(w => w.at > now);
      for (const w of due) w.then();
    }
    if (core._sim_tick()) {
      const w = core._sim_width(), h = core._sim_height();
      if (this.frame?.width !== w || this.frame?.height !== h) this.frame = new ImageData(w, h);
      const at = core._sim_frame();
      this.frame.data.set(core.HEAPU8.subarray(at, at + w * h * 4));
      this.dispatchEvent(new CustomEvent('frame', { detail: this.frame }));
    }
    // Null for nothing said, and for parts that haven't changed.
    const said = core._sim_usb_out();
    if (said) for (const line of core.UTF8ToString(said).split('\n')) if (line) this.dispatchEvent(new CustomEvent('line', { detail: line }));
    const parts = core._sim_parts();
    if (parts) this.dispatchEvent(new CustomEvent('parts', { detail: JSON.parse(core.UTF8ToString(parts)) }));
    this.#sound();
  }

  // The board makes its sound a chunk at a time, at the pace it plays:
  // each is asked for a little before it's due, and what's due goes to the
  // page's audio as one buffer. With no audio yet, or muted, it's made all
  // the same and dropped, so a line still takes as long as it takes.
  // Silent for a second, the page's audio rests until the next sound, as a
  // board's amp is off between sounds: an audio left running reads to the
  // Mac as an app playing sound, and Boop would sway to its own silence.
  static #restAfterS = 1;
  #sound() {
    const now = this.#clock(), core = this.#core;
    if (this.#soundAt < now - 0.2 || this.#soundAt > now + 0.5) this.#soundAt = now;  // the tab slept, or the clock changed: don't catch up
    const chunks = Math.ceil((now + 0.1 - this.#soundAt) * OUT_RATE / CHUNK);
    if (chunks <= 0) return;
    let buffer = null;
    for (let i = 0; i < chunks; i++) {
      const at = core._sim_sound();  // null is silence
      if (!at || !this.audible) continue;
      buffer ??= this.#audio.createBuffer(1, chunks * CHUNK, OUT_RATE);
      const out = buffer.getChannelData(0), samples = new Int16Array(core.HEAPU8.buffer, at, CHUNK);  // 16-bit
      for (let j = 0; j < CHUNK; j++) out[i * CHUNK + j] = samples[j] / 32768;
    }
    if (this.backgroundSound) {
      const extra = this.backgroundSound(this.audible && !buffer ? this.#audio : null, chunks * CHUNK, OUT_RATE);
      buffer ??= extra;
    }
    if (buffer) {
      this.#quiet = 0;
      if (this.#resting) {
        // Its time stood still while it rested: what's due plays as it starts again.
        this.#resting = false;
        this.#audio.resume();
        this.#soundAt = this.#audio.currentTime;
      }
      const source = this.#audio.createBufferSource();
      source.buffer = buffer;
      source.connect(this.#audio.destination);
      source.start(Math.max(this.#soundAt, this.#audio.currentTime));
    }
    this.#soundAt += chunks * CHUNK / OUT_RATE;
    if (!buffer && this.audible && !this.#resting && (this.#quiet += chunks * CHUNK / OUT_RATE) >= Board.#restAfterS) {
      this.#resting = true;
      this.#audio.suspend();
      this.#soundAt = this.#clock();
    }
  }
}

/// The backlight dims the panel that `canvas` shows; the firmware's pixels
/// stay what they are.
export function dim(canvas, backlight = 255) {
  canvas.style.filter = backlight < 255 ? `brightness(${backlight / 255})` : '';
}

/// The board in a hand, as its motion sensor reads it: readings in mg, in
/// the shapes the board knows (firmware/src/app/motion_gesture.h). Flat and
/// still on the desk is 0 0 1000, and so is every board powered on; lying
/// on its face, every reading is the other way up. What each means is the
/// board's to say: this only moves it.
export class Hand {
  #board; #lift = 0; #playing = false;
  /// It's off the desk, in a hand.
  held = false;
  /// It lies face down.
  down = false;

  constructor(board) {
    this.#board = board;
    board.addEventListener('power', () => {
      this.held = this.down = this.#playing = false;
      if (board.on) this.#read(FLAT);
    });
  }

  #read(az) { this.#board.motion(0, 0, this.down ? -az : az); }
  // One move at a time, each reading held by the board's own time
  // (Board.after), from the pass that first reads it: the first starts at
  // the next pass, so no reading is replaced before a pass has read it, nor
  // held a pass longer for starting between two. Done when the last is read.
  #play(readings) {
    this.#playing = true;
    return new Promise(done => {
      const step = i => {
        if (i === readings.length) return done(this.#playing = false);
        this.#read(readings[i][0]);
        this.#board.after(readings[i][1], () => step(i + 1));
      };
      this.#board.after(0, () => step(0));
    });
  }
  shake() { return this.#play(SHAKE); }
  /// A thump on the desk it lies on, or a knock on its case.
  thump() { return this.#play(THUMP); }
  /// Lifted, then held: never quite still, never a jolt, until it's put
  /// down. A shake or a thump meanwhile is played, and the hand's own
  /// unsteadiness waits for it.
  pickUp() {
    if (this.held) return;
    this.held = true;
    const lift = ++this.#lift;
    const tremble = up => {
      if (!this.held || lift !== this.#lift) return;
      if (!this.#playing) this.#read(up ? 1100 : 900);
      this.#board.after(100, () => tremble(!up));
    };
    this.#read(LIFT[0]);
    this.#board.after(LIFT[1], () => tremble(true));
  }
  /// Back on the desk, the way up it was.
  putDown() {
    if (!this.held) return;
    this.held = false;
    if (!this.#playing) this.#read(FLAT);
  }
  /// Turned over to lie on its face, or back up.
  face(down) {
    this.down = down;
    if (!this.#playing) this.#read(FLAT);
  }
}

/// Plays a demo's recording into a board (DemoRecording, which the app's
/// `Boop --headless --demo … --record` writes): every line the app sent
/// the device, when it sent it, so the firmware does what it did, with no
/// app behind it. It fires `cause` for what happens (`{kind, text}`),
/// `effect` for what the creature does about it (words), `time` as it
/// goes, `rewind` before it starts again, and `end`.
export class DemoPlayer extends EventTarget {
  #board; #recording; #next = 0; #at = 0; #from = 0; #timer = 0; #state = null; #told = 0;
  playing = false;

  constructor(board, recording) {
    super();
    if (recording.version !== 1) throw new Error(`a recording of version ${recording.version}, and this page plays 1`);
    this.#board = board;
    this.#recording = recording;
  }

  get length() { return this.#recording.length; }
  /// Seconds into the demo.
  get position() { return this.playing ? Math.min(this.length, this.#at + (performance.now() - this.#from) / 1000) : this.#at; }
  get ended() { return this.#next >= this.#recording.events.length && this.position >= this.length; }

  play() {
    if (this.playing) return;
    if (this.ended) this.#rewind();
    this.playing = true;
    this.#from = performance.now();
    clearInterval(this.#timer);
    this.#timer = setInterval(() => this.#pass(), 30);
  }

  /// The story stops; the board is kept company, as an app keeps it, so
  /// it doesn't take its app for gone.
  pause() {
    if (!this.playing) return;
    this.#at = this.position;
    this.playing = false;
  }

  /// From the top, on a board that knows nothing of the last time.
  restart() {
    this.#rewind();
    this.play();
  }

  stop() { clearInterval(this.#timer); this.playing = false; }

  #rewind() {
    this.#next = 0;
    this.#at = 0;
    this.#state = null;
    this.dispatchEvent(new CustomEvent('rewind'));
  }

  #pass() {
    const now = this.position, events = this.#recording.events;
    while (this.playing && this.#next < events.length && events[this.#next].at <= now) this.#happen(events[this.#next++]);
    // The app says how things stand every 10 s; so does this, while the
    // recording doesn't (paused, or over).
    if (this.#state && performance.now() - this.#told > HEARTBEAT_MS) this.#send(this.#state);
    this.dispatchEvent(new CustomEvent('time', { detail: now }));
    if (this.playing && this.ended) {
      this.#at = this.length;
      this.playing = false;
      this.dispatchEvent(new CustomEvent('end'));
    }
  }

  #send(line) {
    this.#told = performance.now();
    this.#board.send(line);
  }

  // A finger down at the first point, through the rest 60 ms apart, then
  // lifted: slow enough to be a stroke, not a swipe.
  #path(points) {
    const [first, ...rest] = points;
    this.#board.touch(...first);
    rest.forEach(([x, y], i) => setTimeout(() => this.#board.touch(x, y), 60 * (i + 1)));
    setTimeout(() => this.#board.release(), 60 * (rest.length + 1));
  }

  #happen(event) {
    if (event.cause) this.dispatchEvent(new CustomEvent('cause', { detail: event.cause }));
    // A finger on the body, above the nose (a boop there is a gesture),
    // or kept there as long as the recording's hold says, past the board's
    // hold on the needs-you screen (a recording made before it said, 1.2 s),
    // or BOOT pressed, which is the board's own to react to (a press long
    // enough to pass the button's debounce).
    if (event.input === 'tap') {
      this.#board.touch(...TAP);
      this.#board.release();
    }
    if (event.input === 'hold') {
      this.#board.touch(...TAP);
      setTimeout(() => this.#board.release(), (event.hold ?? 1.2) * 1000);
    }
    if (event.input === 'press') {
      this.#board.boot(true);
      setTimeout(() => this.#board.boot(false), 60);
    }
    // A gesture, in the shapes the board knows (firmware/src/app/
    // touch_gesture.h, motion_gesture.h): a stroke drags slowly across the
    // face, a boop taps its nose, a tickle wiggles in one spot, a shake
    // shakes it.
    if (event.input === 'stroke') this.#path(STROKE);
    if (event.input === 'nose') {
      this.#board.touch(160, 134);
      this.#board.release();
    }
    if (event.input === 'tickle') this.#path(TICKLE);
    if (event.input === 'dizzy') {
      (async () => {
        for (const [az, ms] of SHAKE) { this.#board.motion(0, 0, az); await new Promise(r => setTimeout(r, ms)); }
      })();
    }
    if (event.line) {
      if (event.line.startsWith('{"t":"state"')) this.#state = event.line;
      this.#send(event.line);
    }
    if (event.effect) this.dispatchEvent(new CustomEvent('effect', { detail: event.effect }));
  }
}

const STYLE = `
  /* It takes the keyboard for Space, with no ring round the whole board. It shrinks to fit a narrower page,
     unless --fit says none, as a window that fits itself to the board does. */
  :host { display: inline-block; max-width: var(--fit, 100%); font: 12px ui-monospace, SFMono-Regular, Menlo, monospace;
          color: #999; outline: none; }
  /* The AMOLED board: its panel under black glass with round corners, as on the board. */
  .body { background: linear-gradient(#2a2a2a, #1c1c1c); border-radius: 46px; padding: 18px 18px 14px;
          box-shadow: inset 0 1px 0 #3a3a3a, 0 20px 50px rgba(0, 0, 0, .5); }
  /* The board moved as the motion buttons move it: shaken, held up off the desk, a thump on it. */
  .body { transition: transform .25s ease-out, box-shadow .25s ease-out; }
  .body.held { transform: translateY(-10px) rotate(-1deg); box-shadow: inset 0 1px 0 #3a3a3a, 0 36px 64px rgba(0, 0, 0, .6); }
  .body.shake { animation: shake .45s ease-in-out; }
  .body.thump { animation: thump .18s ease-out; }
  @keyframes shake { 20% { transform: translateX(-8px) rotate(-1.5deg); } 40% { transform: translateX(8px) rotate(1.5deg); }
                     60% { transform: translateX(-6px) rotate(-1deg); } 80% { transform: translateX(6px) rotate(1deg); } }
  @keyframes thump { 40% { transform: translateY(4px) scale(.995); } }
  @media (prefers-reduced-motion: reduce) { .body { transition: none; animation: none !important; } }
  .screen { background: #000; border-radius: 34px; padding: 14px; box-shadow: inset 0 0 0 1px #2a2a2a; }
  /* On a screen narrower than the board, it shrinks to fit rather than scroll sideways. */
  @media (max-width: 600px) { .body { padding: 12px 12px 8px; } .screen { padding: 8px; } }
  .screen { position: relative; }
  canvas { display: block; background: transparent; touch-action: none;
           cursor: pointer; width: var(--w); max-width: var(--fit, 100%); height: auto; }
  .finger { position: absolute; left: 50%; top: 50%; width: 46px; height: 46px; margin: -23px; border-radius: 50%;
            border: 2px solid #fff; opacity: 0; pointer-events: none; }
  .finger.down { animation: finger .6s ease-out; }
  @keyframes finger { from { opacity: .9; transform: scale(.3); } to { opacity: 0; transform: scale(1.4); } }
  /* The rows under the screen wrap at its width, never widening the board. */
  .chin, .hands { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 14px; width: 0; min-width: 100%;
                  box-sizing: border-box; }
  .chin { padding: 12px 2px 0; }
  .hands { margin-top: 12px; padding: 10px 2px 0; border-top: 1px solid #2e2e2e; }
  .hands:not(:has(button)) { display: none; }
  .tools { display: flex; flex-wrap: wrap; gap: 6px; }
  .chin .sound { margin-left: auto; }
  button { font: 500 12px system-ui, -apple-system, sans-serif; color: #d0d0d0; background: #323232; border: 1px solid #3e3e3e;
           border-radius: 8px; padding: 5px 11px; cursor: pointer; transition: background .15s, color .15s; }
  button:hover { background: #3c3c3c; }
  button:active, button.down { background: #5a5a5a; }
  button.boot { font-weight: 650; letter-spacing: .08em; padding: 7px 16px; border-radius: 999px; background: #3a3a3a; }
  /* What a page needs first: a browser plays nothing until it's clicked. */
  button.call { background: #f0b956; border-color: #f0b956; color: #1d1d1d; }
  button.call:hover { background: #f5c873; }
  .hint { font: 12px system-ui, -apple-system, sans-serif; color: #7a7a7a; }
  .status { padding: 6px 4px 0; min-height: 1.3em; }
  .demo { margin-top: 10px; width: 0; min-width: 100%; color: #bbb; }
  .bar { display: flex; align-items: center; gap: 8px; }
  .bar .track { flex: 1; height: 4px; border-radius: 2px; background: #333; overflow: hidden; }
  .bar .done { display: block; height: 100%; width: 0; background: #999; }
  .story { list-style: none; margin: 8px 0 0; padding: 0; display: flex; flex-direction: column; gap: 3px; min-height: 9.5em;
           justify-content: flex-end; }
  .story li { padding: 3px 8px; border-radius: 5px; opacity: .45; transition: opacity .3s; }
  .story li.cause { background: #1e1e1e; color: #ddd; }
  .story li.effect { padding-left: 30px; color: #9a9; }
  .story li.new { opacity: 1; }
  .story .icon { display: inline-block; width: 1.4em; }
`;

// A cause's kind, as an icon (DemoScript.Cause).
const ICONS = { prompt: '💬', tool: '⚙', tool_failed: '✕', compact: '⇊', tap: '👆', hold: '☝', needs_you: '✋', talk: '🎙', back: '☀',
                wait: '⏳', done: '✓', failed: '✕', stopped: '■' };

// Outside a browser (the tests, under Node) there's no element to be.
const Element = globalThis.HTMLElement ?? class {};

/// <boop-simulator zoom="2" voice="voice.bin" usb="ws://…/usb" demo="demo.json"
///                 board-id="b00p-left" controls motion>
/// The board, drawn as a thing on a desk, with its BOOT button and a Sound
/// button (a browser plays nothing until a click). `voice` is a voice file
/// to fetch for its card; `usb` a WebSocket that is its USB cable, one
/// line a message each way (serve.py's, which leads to the Mac app and the
/// tools); `controls` adds power, reset and card buttons, and `motion`
/// the motion sensor's: shake, pick up and put down, a thump on the desk,
/// face down and up. `demo` is a
/// recording to play (DemoPlayer), told as a story under the board: what
/// happens, and what the creature does about it. `board-id` is the board's
/// id, its hello's, so boards on one page differ.
/// `element.board` is its Board, and `element.demo` its
/// DemoPlayer, once `ready` has fired.
export class BoopSimulator extends Element {
  static observedAttributes = ['zoom'];
  board = null;
  demo = null;
  #root; #canvas; #context; #status;
  #parts = {}; #recording = null; #plugged = false;
  #labels = [];  // each button's words, and its look, to show again when something changes
  #soundChosen = false;  // Sound on or off was clicked: the first touch no longer turns it on

  connectedCallback() {
    if (this.#root) return;
    this.#root = this.attachShadow({ mode: 'open' });
    this.#root.innerHTML = `<style>${STYLE}</style>
      <div class="body">
        <div class="screen"><canvas></canvas><span class="finger"></span></div>
        <div class="chin">
          <button class="boot" title="BOOT: a tap, or hold to talk (Space)">BOOT</button>
          <span class="hint">hold to talk · Space</span>
          <span class="tools sound"></span>
        </div>
        <div class="hands"><span class="tools power"></span><span class="tools motion"></span></div>
      </div>
      <div class="status" part="status"></div>
      <div class="demo" hidden>
        <div class="bar"><span class="tools"></span><span class="track"><span class="done"></span></span><span class="clock"></span></div>
        <ol class="story"></ol>
      </div>`;
    this.#canvas = this.#root.querySelector('canvas');
    this.#context = this.#canvas.getContext('2d');
    this.#status = this.#root.querySelector('.status');
    this.tabIndex = 0;
    this.#start();
  }

  disconnectedCallback() {
    this.demo?.stop();
    this.board?.power(false);
  }
  attributeChangedCallback(name, was, now) {
    if (!this.board || was === now) return;
    if (name === 'zoom') this.#size(this.#canvas.width, this.#canvas.height);
  }

  get zoom() { return Number(this.getAttribute('zoom')) || 1; }

  /// Power, and the RESET button: off and on again.
  power(on) {
    this.board.power(on, { id: this.getAttribute('board-id') || undefined });
  }
  reset() { this.power(true); }

  async #start() {
    const demo = this.getAttribute('demo');
    if (demo) {
      try { this.#recording = await (await fetch(demo)).json(); } catch { this.#status.textContent = `no demo at ${demo}`; }
    }
    this.#size(...PANEL);
    // The voice file comes while the core does, and goes in the slot before
    // the first power-on, as a board boots with its card in: its first
    // hello names the voice, so a host that asks at once hears it.
    const voice = this.getAttribute('voice');
    const card = voice ? fetch(voice).then(got => got.ok ? got.arrayBuffer() : null).catch(() => null) : null;
    let board;
    try {
      board = this.board = await Board.make();
    } catch {
      this.#status.textContent = 'no build of the board: run simulator/web/build.sh';
      return;
    }
    board.addEventListener('frame', e => this.#draw(e.detail));
    board.addEventListener('parts', e => { this.#parts = e.detail; this.#show(); });
    board.addEventListener('power', e => {
      this.#parts = {};
      if (!e.detail) this.#context.clearRect(0, 0, this.#canvas.width, this.#canvas.height);
      this.#show();
    });
    this.#inputs();
    this.#cable(this.getAttribute('usb'));
    this.#controls();
    const bytes = await card;  // none: a board with no card
    if (bytes) board.insertCard(new Uint8Array(bytes));
    this.power(true);
    if (this.#recording) this.#story();
    this.dispatchEvent(new CustomEvent('ready'));
  }

  #size(w, h) {
    if (this.#canvas.width !== w || this.#canvas.height !== h) { this.#canvas.width = w; this.#canvas.height = h; }
    this.#canvas.style.setProperty('--w', `${w * this.zoom}px`);
  }

  #draw(frame) {
    this.#size(frame.width, frame.height);
    this.#context.putImageData(frame, 0, 0);
  }

  // The board's parts, and every button's words, as they are now.
  #show() {
    const p = this.#parts, on = this.board.on;
    dim(this.#canvas, p.backlight);
    const usb = this.hasAttribute('usb') ? ` · usb ${this.#plugged ? 'plugged in' : 'unplugged'}` : '';
    const who = this.getAttribute('board-id') ? `${this.getAttribute('board-id')} · ` : '';
    this.#status.textContent = on ? `${who}gel${usb} · card: ${p.card ?? '…'} · sound ${this.board.audible ? 'on' : 'off'}` : 'off';
    for (const [button, words, call] of this.#labels) {
      button.textContent = words();
      button.classList.toggle('call', !!call?.());
    }
  }

  // A button whose words follow what it would do now, standing out while
  // `call` says it's what to click next.
  #button(tools, words, run, call) {
    const button = document.createElement('button');
    button.textContent = words();
    button.addEventListener('click', async () => { await run(); this.#show(); });
    this.#labels.push([button, words, call]);
    tools.append(button);
    button.classList.toggle('call', !!call?.());
  }

  // The first touch of the board, its screen or BOOT, turns the sound on,
  // as a click on Sound on would: a browser lets a page play only after
  // one. Once Sound on or off has been clicked, that's the choice.
  #wake() {
    if (this.#soundChosen || this.board.audible) return;
    this.#soundChosen = true;
    this.board.unmute().then(() => this.#show());
  }

  #inputs() {
    const board = this.board, canvas = this.#canvas;
    const at = e => {
      const r = canvas.getBoundingClientRect();
      board.touch((e.clientX - r.left) / r.width * CANVAS[0], (e.clientY - r.top) / r.height * CANVAS[1]);
    };
    canvas.addEventListener('pointerdown', e => { canvas.setPointerCapture(e.pointerId); this.#wake(); at(e); });
    canvas.addEventListener('pointermove', e => { if (e.buttons) at(e); });
    for (const up of ['pointerup', 'pointercancel']) canvas.addEventListener(up, () => board.release());
    const boot = this.#root.querySelector('.boot');
    const press = down => {
      if (down) this.#wake();
      boot.classList.toggle('down', down);
      board.boot(down);
    };
    boot.addEventListener('pointerdown', e => { boot.setPointerCapture(e.pointerId); press(true); });
    for (const up of ['pointerup', 'pointercancel']) boot.addEventListener(up, () => press(false));
    // Space is BOOT too, while the board has the keyboard.
    this.addEventListener('keydown', e => { if (e.code === 'Space') { e.preventDefault(); if (!e.repeat) press(true); } });
    this.addEventListener('keyup', e => { if (e.code === 'Space') press(false); });
  }

  // The USB cable: the board's lines out, a host's lines in. It's in while
  // the board is on, plugged in afresh at every power-on and reset, so the
  // host sees the board go and come back, as a board's Bluetooth link drops
  // when it restarts (serve.py hangs up on its clients then). It's plugged
  // in again a second after it drops, as the Mac's side does.
  #cable(url) {
    if (!url) return;
    let socket = null, retry = 0;
    const plug = () => {
      clearTimeout(retry);
      if (socket) { socket.onclose = null; socket.close(); socket = null; this.#plugged = false; }
      if (!this.board.on) return this.#show();
      const s = socket = new WebSocket(url);
      s.onmessage = e => { for (const line of String(e.data).split('\n')) if (line) this.board.send(line); };
      s.onopen = () => { this.#plugged = true; this.#show(); };
      s.onclose = () => {
        if (socket !== s) return;
        socket = null;
        this.#plugged = false;
        this.#show();
        retry = setTimeout(plug, 1000);
      };
    };
    this.board.addEventListener('line', e => { if (socket?.readyState === WebSocket.OPEN) socket.send(e.detail); });
    this.board.addEventListener('power', plug);
    plug();
  }

  #controls() {
    const tools = this.#root.querySelector('.hands .power'), board = this.board;
    if (this.hasAttribute('controls')) {
      this.#button(tools, () => board.on ? 'Power off' : 'Power on', () => this.power(!board.on));
      this.#button(tools, () => 'Reset', () => this.reset());
      this.#button(tools, () => this.#parts.card === 'no card' ? 'Insert card' : 'Eject card',
                   () => this.#parts.card === 'no card' ? board.insertCard() : board.ejectCard());
    }
    this.#button(this.#root.querySelector('.chin .sound'), () => board.audible ? 'Sound off' : 'Sound on', () => {
      this.#soundChosen = true;
      return board.audible ? board.mute() : board.unmute();
    }, () => !board.audible);
    if (this.hasAttribute('motion')) this.#motion(this.#root.querySelector('.hands .motion'));
  }

  // The motion sensor's buttons, which move the board as a hand would (Hand).
  #motion(tools) {
    const hand = new Hand(this.board), body = this.#root.querySelector('.body');
    // The case moves as the board does, once for a shake or a thump.
    const move = name => {
      body.classList.remove(name);
      void body.offsetWidth;
      body.classList.add(name);
      body.addEventListener('animationend', () => body.classList.remove(name), { once: true });
    };
    this.#button(tools, () => 'Shake', () => { move('shake'); return hand.shake(); });
    this.#button(tools, () => hand.held ? 'Put down' : 'Pick up', () => {
      if (hand.held) hand.putDown(); else hand.pickUp();
      body.classList.toggle('held', hand.held);
    });
    this.#button(tools, () => 'Thump', () => { move('thump'); return hand.thump(); });
    this.#button(tools, () => hand.down ? 'Face up' : 'Face down', () => hand.face(!hand.down));
    // Each board powered on lies flat on the desk, so it's still.
    this.board.addEventListener('power', () => body.classList.remove('held'));
  }

  // A demo, told under the board: what happens, and what the creature does.
  #story() {
    const root = this.#root.querySelector('.demo'), story = root.querySelector('.story');
    const done = root.querySelector('.done'), clock = root.querySelector('.clock'), finger = this.#root.querySelector('.finger');
    const player = this.demo = new DemoPlayer(this.board, this.#recording);
    const time = t => `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`;
    const row = (kind, text, icon) => {
      for (const old of story.querySelectorAll(kind === 'cause' ? '.new' : '.effect.new')) old.classList.remove('new');
      const li = document.createElement('li');
      li.className = `${kind} new`;
      if (icon) { const i = document.createElement('span'); i.className = 'icon'; i.textContent = icon; li.append(i); }
      li.append(text);
      story.append(li);
      while (story.children.length > 6) story.firstChild.remove();
    };
    player.addEventListener('cause', e => {
      row('cause', e.detail.text, ICONS[e.detail.kind] ?? '·');
      if (e.detail.kind === 'tap') { finger.classList.remove('down'); void finger.offsetWidth; finger.classList.add('down'); }
    });
    player.addEventListener('effect', e => row('effect', e.detail));
    player.addEventListener('time', e => {
      const words = `${time(e.detail)} / ${time(player.length)}`;
      if (words !== clock.textContent) clock.textContent = words;
      done.style.width = `${Math.min(100, e.detail / player.length * 100)}%`;
    });
    player.addEventListener('end', () => this.#show());
    player.addEventListener('rewind', () => { story.replaceChildren(); this.reset(); });
    const tools = root.querySelector('.tools');
    this.#button(tools, () => player.playing ? 'Pause' : player.ended ? 'Replay' : 'Play', () => player.playing ? player.pause() : player.play());
    this.#button(tools, () => 'Restart', () => player.restart());
    root.hidden = false;
    player.play();
    this.#show();
  }
}

if (typeof customElements !== 'undefined' && !customElements.get('boop-simulator')) customElements.define('boop-simulator', BoopSimulator);
