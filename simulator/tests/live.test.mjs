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
globalThis.requestAnimationFrame = fn => frames.push(fn);

async function quiet(first = WORKING) {
  Object.defineProperty(globalThis, 'performance', { configurable: true, writable: true, value: { now: () => clock } });
  frames = [];
  const { Board } = await import(path.join(dist, 'boop-simulator.js'));
  const { QuietBoard } = await import(path.join(dist, 'live.js'));
  const posted = [], board = await Board.make();
  const boop = new QuietBoard(board, { post: async (frame, alone) => { posted.push({ w: frame.width, h: frame.height, alone }); } });
  if (first) boop.send(first);
  await turn();
  return {
    boop, board, posted,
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

test('a quiet page makes no sound and reaches nothing but the app', () => {
  const html = readFileSync(path.join(repo, 'simulator/web/quiet.html'), 'utf8'), script = readFileSync(path.join(repo, 'simulator/web/live.js'), 'utf8');
  for (const rule of ["default-src 'none'", "connect-src 'self'"]) assert.ok(html.includes(rule), rule);
  assert.ok(!/unmute|AudioContext|XMLHttpRequest|https?:/.test((html + script).replace(/^\s*\/\/.*$|<!--[\s\S]*?-->/gm, '')));
});
