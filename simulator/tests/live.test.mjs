// Boop in the Mac app's own windows (web/live.js): a board's picture handed
// to the app, and the quiet board that runs when there's no body on the
// screen, on the real core with a clock the test moves. That it draws what
// the board draws is `boopctl mirror`'s. Needs simulator/web/build.sh.
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const dist = path.join(repo, 'simulator/web/dist');
const skip = existsSync(path.join(dist, 'live.js')) ? false : 'the page isn\'t built: simulator/web/build.sh';
const WORKING = '{"t":"state","base":"working","act":"terminal","mood":"happy","busy":1,"vol":6}';
const turn = () => new Promise(r => setImmediate(r));

// A quiet board on a page whose time moves only by `run`, display
// refreshes included, each refresh's pass `late(i)` ms after it.
let clock = 1000;
globalThis.ImageData ??= class { constructor(w, h) { Object.assign(this, { width: w, height: h, data: new Uint8ClampedArray(w * h * 4) }); } };
let frames = [];
/// The last picture handed over.
let last;
globalThis.requestAnimationFrame = fn => frames.push(fn);

async function quiet(first = WORKING, free = false, more = {}) {
  Object.defineProperty(globalThis, 'performance', { configurable: true, writable: true, value: { now: () => clock } });
  frames = [];
  const { Board } = await import(path.join(dist, 'boop-simulator.js'));
  const { QuietBoard } = await import(path.join(dist, 'live.js'));
  const posted = [], touched = [], board = await Board.make();
  const boop = new QuietBoard(board, { post: async (frame, alone) => { posted.push({ w: frame.width, h: frame.height, alone }); last = frame; }, free, touched: line => touched.push(JSON.parse(line)), ...more });
  if (first) boop.send(first);
  await turn();
  return {
    boop, board, posted, touched,
    async run(seconds, hz = 60, late = () => 0) {
      for (let i = 0; i < seconds * hz; i++) {
        clock += 1000 / hz;
        const due = frames, at = clock;
        frames = [];
        clock = at + late(i);
        for (const fn of due) fn(at);
        clock = at;
        await turn();
      }
    },
  };
}

test('draws only while shown, and every frame the board draws on any display', { skip }, async () => {
  const p = await quiet();
  assert.deepEqual(p.posted, [{ w: 502, h: 410, alone: true }], 'its first picture is there before it\'s shown');
  await p.run(3);
  assert.equal(p.posted.length, 1, 'one not shown draws nothing');
  p.boop.shown(true);
  await turn();
  const from = p.posted.length;
  assert.ok(from > 1, 'shown, it hands over where it is now at once');
  for (const [hz, least, most] of [[120, 58, 61], [60, 58, 61], [72, 57, 62], [50, 49, 50]]) {
    await p.run(0.5, hz);
    const before = p.posted.length;
    await p.run(1, hz);
    const drew = p.posted.length - before;
    assert.ok(drew >= least && drew <= most, `${hz} Hz drew ${drew} frames in a second`);
  }
  const before = p.posted.length;
  await p.run(1, 60, i => (i % 2 ? 0.2 : 2.5));
  const drew = p.posted.length - before;
  assert.ok(drew >= 58 && drew <= 61, `passes late by 0.2 and 2.5 ms in turn drew ${drew} frames in a second, not 60`);
  p.boop.shown(false);
  const closed = p.posted.length;
  await p.run(2);
  assert.equal(p.posted.length, closed, 'hiding stops the drawing');
});

test('starts settled in its first state, and the Mac\'s keepalive keeps it', { skip }, async () => {
  const p = await quiet();
  const s = p.boop.state();
  assert.deepEqual([s.screen, s.base, s.act, s.mood], ['face', 'working', 'terminal', 'happy']);
  for (let at = 10; at <= 90; at += 10) {  // three times the board's 30 s without its Mac
    await p.run(10, 10);
    p.boop.send(WORKING);
    if (at === 40) p.boop.shown(true);
  }
  assert.equal(p.boop.state().screen, 'face');
});

test('plays a reaction it\'s sent, and a tap is a finger on its screen or BOOT', { skip }, async () => {
  const p = await quiet();
  p.boop.shown(true);
  p.boop.send('{"t":"do","id":7,"name":"task_complete","play":"next","ttl":5000,"args":{"outcome":"success"}}');
  assert.equal(p.boop.state().moment?.anim, 'task_complete');
  await p.run(10);
  p.boop.tap(false);
  await p.run(0.2);
  assert.equal(p.boop.state().moment?.anim, 'poked');
  await p.run(10);
  p.boop.tap(true);
  await p.run(0.3);
  assert.equal(p.boop.state().moment?.anim, 'poked', 'BOOT, with no agent to hand over, pokes');
});

test('a snapshot is a frozen board\'s one frame, and says what it shows', { skip }, async () => {
  const p = await quiet(null);
  const shows = await p.boop.snapshot('{"t":"state","base":"idle","mood":"proud","busy":0,"attn":{"agent":"codex","project":"Boop","more":0,"id":3},"vol":0}');
  assert.deepEqual(shows, { screen: 'needs_you', base: 'idle', act: null, mood: 'proud' });
  assert.equal(p.posted.length, 1, 'its picture went before the answer');
});

// The popover's words for what the face is doing come from here, by a name
// the pack has a line for: none at first, then a pastime dealt within its rest.
test('says what its face is doing to pass the time, by a name the pack has words for', { skip }, async () => {
  const known = new Set(readFileSync(path.join(repo, 'characters/boop/mac/passing.tsv'), 'utf8').split('\n')
    .filter(l => l && !l.startsWith('#')).map(l => l.split('\t')[1]));
  const state = '{"t":"state","base":"idle","mood":"calm","idle":1,"vol":0,"when":["tier3"]}';
  const p = await quiet(state), seen = new Set();
  p.boop.shown(true);
  for (let i = 0; i < 120; i++) {  // a rest is 20 to 45 s (kRestMinMs, kRestMaxMs)
    if (i % 10 === 9) p.boop.send(state);
    await p.run(1, 20);
    if (p.boop.passing) seen.add(p.boop.passing);
  }
  assert.ok(seen.size > 0, 'a pastime in 2 minutes');
  for (const name of seen) assert.ok(known.has(name), name);
});

// The window's Boop takes the mouse as the board takes a finger, and says
// what it made of it; what the real board felt it plays, and says nothing.
test('your mouse is a finger on it, and only that is told', { skip }, async () => {
  const p = await quiet('{"t":"state","base":"idle","mood":"calm","idle":3,"attn":null,"pips":"i0i1i2","vol":0}', true);
  p.boop.shown(true);
  await p.run(1);
  const act = () => p.boop.state().moment?.anim ?? null;
  const drag = async path => {
    for (const [x, y] of path) p.boop.touch(x / 320, y / 240), await p.run(0.06);
    p.boop.release();
    await p.run(0.2);
  };
  await drag([[160, 90]]);
  assert.deepEqual(p.touched.map(e => [e.kind, e.did]), [['tap', 'poked']]);
  assert.equal(act(), 'poked');
  await p.run(6);
  const { STROKE } = await import(path.join(dist, 'boop-simulator.js'));
  await drag(STROKE);
  assert.deepEqual(p.touched.slice(1).map(e => [e.kind, e.did]), [['gesture', 'stroke']]);
  await p.run(6);
  // Under it and over it, where a board has its agents: nothing.
  await drag([[160, 228]]);
  await drag([[160, 8]]);
  await drag([[160, 230], [160, 190], [160, 120]]);
  assert.equal(p.touched.length, 2, JSON.stringify(p.touched));
  // The real board's own.
  p.boop.felt('stroke');
  await p.run(0.1);
  assert.equal(act(), 'gesture');
  await p.run(6);
  p.boop.felt('stroke');
  await p.run(0.1);
  assert.equal(act(), 'gesture', 'and again');
  await p.run(6);
  p.boop.tap(false);
  await p.run(0.3);
  assert.equal(p.touched.length, 2);
});

/// How many cream pixels the last picture has where a sign is held.
const cream = () => {
  let n = 0;
  for (let y = 265; y < 328; y++) for (let x = 100; x < 402; x++) {
    const at = (y * last.width + x) * 4;
    if (last.data[at] > 225 && last.data[at + 1] > 220 && last.data[at + 2] > 200) n++;
  }
  return n;
};

test('holds up its words on a sign, as the board does', { skip }, async () => {
  const p = await quiet('{"t":"state","base":"idle","mood":"calm","vol":0}', true);
  p.boop.shown(true);
  const play = args => p.boop.send(JSON.stringify({ t: 'do', name: 'react', play: 'now', args }));
  await p.run(1);
  const none = cream();
  for (const args of [{ mood: 'happy', sign: 'good morning!' }, { mood: 'proud', gold: 'level 4!' }]) {
    play(args);
    await p.run(2);
    assert.ok(cream() > none + 4000, `${JSON.stringify(args)}: up`);
    await p.run(10);
    assert.ok(cream() < none + 200, 'and put down again');
  }
});

// What fades does so by getting darker on the black glass; over the
// window's sky it has to get clearer.
test('a stroke that fades is light, never dark paint', { skip }, async () => {
  const { cutFree } = await import(path.join(dist, 'live.js'));
  const w = 80, h = 60, data = new Uint8ClampedArray(w * h * 4);
  const put = (x0, y0, x1, y1, c) => { for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) data.set([...c, 255], (y * w + x) * 4); };
  put(0, 0, w, h, [0, 0, 0]);
  put(30, 20, 60, 50, [40, 90, 160]); // a body
  put(20, 25, 23, 40, [50, 60, 60]); // a stroke beside it
  put(23, 44, 30, 47, [50, 60, 60]); // and one that touches it
  put(64, 20, 78, 40, [90, 60, 20]); // a glow
  const cut = cutFree({ data, width: w, height: h }).data, alpha = (x, y) => cut[(y * w + x) * 4 + 3];
  assert.ok(alpha(21, 32) <= 62, `the stroke, ${alpha(21, 32)}`);
  assert.ok(alpha(26, 45) <= 62, `the one that touches, ${alpha(26, 45)}`);
  assert.ok(alpha(71, 30) <= 92, `the glow, ${alpha(71, 30)}`);
  assert.equal(alpha(45, 35), 255, 'the body is whole');
});

// A tile close up on Boop shows the whole screen while there's a card in
// its hands, so the board says when there is.
test('says when a card is on its screen', { skip }, async () => {
  const p = await quiet(WORKING);
  p.boop.shown(true);
  await p.run(1);
  assert.equal(p.posted.at(-1).alone, true);
  p.boop.send(WORKING.replace('}', ',"card":{"k":"ship","on":1,"t":"All 214 pass","d":"in 12 s"}}'));
  await p.run(2);
  assert.equal(p.posted.at(-1).alone, false);
  p.boop.send(WORKING);
  await p.run(2);
  assert.equal(p.posted.at(-1).alone, true);
});

test('a slow window skips pictures, never the last, and gets none it didn\'t ask for', { skip }, async () => {
  const { Picture } = await import(path.join(dist, 'live.js'));
  const board = Object.assign(new EventTarget(), { frame: null, alone: true });
  const got = [], waiting = [];
  const picture = new Picture(board, frame => new Promise(done => { got.push(frame); waiting.push(done); }));
  const draw = n => { board.frame = n; board.dispatchEvent(new Event('frame')); };
  draw(1);
  assert.deepEqual(got, []);
  picture.share(true);
  for (const n of [2, 3, 4, 5]) draw(n);
  assert.deepEqual(got, [1, 2], 'two on their way at most');
  waiting.shift()();
  await turn();
  assert.deepEqual(got, [1, 2, 5], 'then the newest');
  picture.share(false);
  draw(6);
  while (waiting.length) waiting.shift()();
  await turn();
  assert.deepEqual(got, [1, 2, 5]);
});

test('its page reaches nothing but the app, and is unmuted only as Boop\'s body', () => {
  const html = readFileSync(path.join(repo, 'simulator/web/quiet.html'), 'utf8'), script = readFileSync(path.join(repo, 'simulator/web/live.js'), 'utf8');
  for (const rule of ["default-src 'none'", "connect-src 'self'"]) assert.ok(html.includes(rule), rule);
  const code = (html + script).replace(/^\s*\/\/.*$|<!--[\s\S]*?-->/gm, '');
  assert.ok(!/AudioContext|XMLHttpRequest|https?:/.test(code));
  assert.equal(code.match(/unmute/g).length, 1, 'only in `live`');
});

// The menu bar's window stands Boop on its own ground. A dark box, a comb
// of an edge or half a small Boop there is the board's glass left behind.
test('cuts Boop free of the glass whole, with none of the board\'s own words and lights', { skip }, async () => {
  const p = await quiet('{"t":"state","base":"working","act":"code","mood":"happy","busy":3,"pips":"w0w1w2","pipn":3,"vol":0}', true);
  p.boop.shown(true);
  await p.run(2);
  const { data, width: w, height: h } = last, alpha = (x, y) => data[(y * w + x) * 4 + 3];
  let solid = 0;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const i = (y * w + x) * 4, a = data[i + 3];
    assert.ok(Math.max(data[i], data[i + 1], data[i + 2]) <= a, `more light than its alpha at ${x},${y}`);
    if (a > 200) solid++;
    if (y >= 328) assert.ok(a < 40, `something in the lane, at ${x},${y}`);
  }
  assert.ok(solid > 40000, `Boop and its desk are there: ${solid} pixels`);
  for (const [x, y] of [[2, 2], [w - 3, 2], [w / 2, 8], [2, 200], [w - 3, 200]]) assert.ok(alpha(x, y) < 40, `glass left at ${x},${y}`);
});

test('a cut goes round corners, and keeps the dark inside', { skip }, async () => {
  const { cutFree } = await import(path.join(dist, 'live.js'));
  // A lit ring with a gap low on its right, a post before the gap, and an
  // eye, closed in, in a lit block.
  const w = 40, data = new Uint8ClampedArray(w * w * 4);
  const lit = (x0, y0, x1, y1, v) => { for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) data.set([v, v, v, 255], (y * w + x) * 4); };
  lit(0, 0, w, w, 0);
  lit(5, 5, 30, 30, 200), lit(9, 9, 26, 26, 0), lit(26, 20, 30, 24, 0), lit(33, 15, 36, 28, 200);
  lit(12, 12, 22, 22, 200), lit(16, 16, 18, 18, 0);
  const cut = cutFree({ data, width: w, height: w }), alpha = (x, y) => cut.data[(y * w + x) * 4 + 3];
  assert.equal(alpha(10, 10), 0, 'the dark behind the gap is glass');
  assert.equal(alpha(17, 17), 255, 'the eye stays');
  assert.equal(alpha(7, 15), 255, 'the ring stays');
  // Its foot: a bright rim, and the dark of the body behind it.
  lit(0, 0, w, w, 0), lit(5, 5, 30, 30, 90), lit(5, 29, 30, 30, 240);
  const foot = cutFree({ data, width: w, height: w });
  for (let y = 24; y < 28; y++) assert.equal(foot.data[(y * w + 17) * 4 + 3], 255, `nothing shows through it, ${30 - y} in`);
});

// A worker whose messages come when the test says, and a page's audio that
// keeps what it was given to play.
function speaker() {
  const heard = [], timers = new Set();
  globalThis.Worker = class {
    constructor() { timers.add(this); }
    postMessage(ms) { this.due = clock + ms; }
    terminate() { timers.delete(this); }
  };
  URL.createObjectURL = () => 'blob:timer';
  globalThis.AudioContext = class {
    state = 'suspended';
    get currentTime() { return clock / 1000; }
    async resume() { this.state = 'running'; }
    async suspend() { this.state = 'suspended'; }
    createBuffer(_, length) { const data = new Float32Array(length); return { getChannelData: () => data }; }
    createBufferSource() { return { connect() {}, start() { heard.push(clock); } }; }
  };
  return {
    heard, timers,
    async run(seconds) {
      let passes = 0;
      for (const end = clock + seconds * 1000; clock < end;) {
        clock += 5;
        for (const t of [...timers]) if (t.due <= clock) { t.due = Infinity; passes++; t.onmessage(); }
        await turn();
      }
      return passes;
    },
  };
}
const HOP = id => `{"t":"do","id":${id},"name":"task_complete","play":"next","ttl":60000,"args":{"mood":"happy","loops":1,"say":{"take":"word.success.done__happy"}}}`;
const VOICE = path.join(repo, 'characters/boop/voice/voice.bin');
const mute = skip || (existsSync(VOICE) ? false : 'no voice file: make -C internal build');

test('with no board it is Boop\'s body: plugged in, heard, and hardly running while it waits', { skip: mute }, async () => {
  const s = speaker(), said = [];
  const p = await quiet(WORKING, true, { said: line => said.push(JSON.parse(line)), voice: async () => readFileSync(VOICE) });
  p.boop.send(HOP(1));
  await s.run(5);
  assert.deepEqual([said, s.heard, s.timers.size], [[], [], 0], 'a mirror says nothing and makes no sound');

  await p.boop.live(true);
  p.boop.send('{"t":"hello"}');
  await s.run(1);
  assert.match(said.find(l => l.t === 'hello')?.voice ?? '', /^[0-9a-f]{12}$/, 'it says hello on its link, with its card in');
  assert.equal(p.posted.length, 1, 'and draws for no window that isn\'t open');
  await s.run(5);
  const waits = await s.run(10);
  assert.ok(waits >= 30 && waits <= 50, `it waits at about 4 passes a second: ${waits / 10}`);

  const quietBefore = s.heard.length;
  p.boop.send(HOP(2));
  const plays = await s.run(1);
  assert.ok(plays >= 20, `and plays at a board's pace: ${plays}`);
  await s.run(12);
  assert.ok(s.heard.length > quietBefore, 'it\'s heard');
  assert.ok(said.some(l => l.kind === 'ended' && l.data?.id === 2), 'and says the Moment ended');

  // The Mac's own speech comes as a stream, as it does to a board.
  assert.deepEqual(said.find(l => l.t === 'hello').streams, ['voice']);
  await s.run(5);
  const before = s.heard.length, block = Buffer.concat([Buffer.from([0, 0, 40, 0]), Buffer.alloc(320, 0x3b)]);
  p.boop.send(`{"t":"stream","id":9,"n":0,"ch":"voice","size":${25 * block.length},"info":{"fmt":"ima_adpcm","rate":16000,"block":324}}`);
  for (let n = 1; n <= 25; n++) {
    p.boop.send(`{"t":"stream","id":9,"n":${n},"d":"${block.toString('base64')}"}`);
    await s.run(0.03);
  }
  p.boop.send('{"t":"stream","id":9,"n":26,"end":true}');
  await s.run(3);
  const report = said.find(l => l.kind === 'stream')?.data;
  assert.equal(report?.how, 'end');
  assert.equal(report.underruns, 0);
  assert.ok(report.played_ms > 900 && s.heard.length > before, 'it\'s heard, whole');
  await s.run(5);

  // Volume 0 is silence, here as on a board.
  p.boop.send(WORKING.replace('"vol":6', '"vol":0'));
  await s.run(2);
  const muted = s.heard.length;
  p.boop.send(HOP(3));
  await s.run(12);
  assert.equal(s.heard.length, muted, 'muted, it makes no sound');
  p.boop.send(WORKING);

  // A board comes: what it's saying it ends, and then it's a mirror again.
  p.boop.send(HOP(4));
  for (let i = 0; i < 400 && s.heard.length === muted; i++) await s.run(0.02);
  const going = s.heard.length, lines = said.length;
  assert.ok(going > muted);
  await p.boop.live(false);
  await s.run(12);
  assert.ok(s.heard.length > going, 'the sound it was making goes on');
  assert.equal(said.length, lines, 'with nothing said on its link');
  assert.equal(s.timers.size, 0, 'then it stops');

  // And a board that starts to play cuts it short.
  await p.boop.live(true);
  const from = s.heard.length;
  p.boop.send(HOP(5));
  for (let i = 0; i < 400 && s.heard.length === from; i++) await s.run(0.02);
  assert.ok(s.heard.length > from);
  await p.boop.live(false);
  p.boop.send(HOP(6));
  const cut = s.heard.length;
  await s.run(12);
  assert.equal(s.heard.length, cut, 'one voice at a time');
  delete globalThis.Worker; delete globalThis.AudioContext;
});
