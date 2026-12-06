// The simulator's core as the browser runs it (simulator/README.md): the
// WebAssembly build, driven as the page drives it, the page's demo player,
// and its USB cable (web/serve.py). Needs simulator/web/build.sh to have run.
//   node --test simulator/tests/*.test.mjs
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import net from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const dist = path.join(repo, 'simulator/web/dist');
// The voice of the character pack in use (characters/CHARACTER.md §2, §8).
const inUse = execFileSync('python3', [path.join(repo, 'characters/charactergen.py'), '--which'], { encoding: 'utf8' }).trim();
const voice = path.join(inUse, 'voice/voice.bin');
const skip = existsSync(path.join(dist, 'boop-sim.wasm')) ? false : 'the page isn\'t built: simulator/web/build.sh';
const needsVoice = skip || (existsSync(voice) ? false : 'the chosen character pack has no voice');
const sleep = ms => new Promise(r => setTimeout(r, ms));

const WORKING = { t: 'state', base: 'working', mood: 'calm', busy: 1, vol: 6 };
const QUIET = { ...WORKING, base: 'idle', busy: 0 };  // a face that makes no sound of its own
const GO = { t: 'do', id: 1, name: 'react', play: 'now', args: { say: { take: 'word.success.done__happy' } } };

/// The core, with what the page's script does around it: the staged pack's build in dist/.
async function board(env = {}) {
  const { default: make } = await import(path.join(dist, 'boop-sim.js'));
  const core = await make();
  const setenv = core.cwrap('sim_env', null, ['string', 'string']);
  const usb = core.cwrap('sim_usb', null, ['string']);
  const b = {
    core, frames: [], lines: [], parts: {},
    input: core.cwrap('sim_input', null, ['string']),
    power(on) {
      for (const [k, v] of Object.entries(env)) setenv(k, v);
      core._sim_power(on ? 1 : 0);
    },
    send: message => usb(JSON.stringify(message) + '\n'),
    insert(bytes) {
      const at = core._sim_card(bytes.length);
      core.HEAPU8.set(bytes, at);
      b.input('card in');
    },
    /// The board's loop for this long, as the page runs it.
    async run(ms) {
      for (const end = Date.now() + ms; Date.now() < end; await sleep(2)) {
        if (core._sim_tick()) b.frames.push([core._sim_width(), core._sim_height()]);
        const said = core._sim_usb_out(), parts = core._sim_parts();
        if (said) for (const line of core.UTF8ToString(said).split('\n')) if (line.startsWith('{')) b.lines.push(JSON.parse(line));
        if (parts) b.parts = JSON.parse(core.UTF8ToString(parts));
      }
    },
    async request(message, ms = 100) {
      const before = b.lines.length;
      b.send(message);
      await b.run(ms);
      const reply = b.lines.slice(before).filter(m => m.t === message.t).pop();
      assert.ok(reply, `no reply to ${JSON.stringify(message)}`);
      return reply;
    },
    /// The page's audio asking for chunks until a sound has come and gone: how many had sound.
    async listen() {
      let loud = 0;
      for (let i = 0; i < 400; i++) {
        if (core._sim_sound()) loud++;
        else if (loud) break;
        if (i % 8 === 0) await b.run(4);
      }
      return loud;
    },
  };
  b.power(true);
  return b;
}

test('it says hello and draws in real time', { skip }, async () => {
  const b = await board();
  const hello = await b.request({ t: 'hello' });
  assert.deepEqual([hello.app, hello.fw, hello.face], ['boop', 'sim', 'gel']);
  b.send(WORKING);
  await b.run(1000);
  assert.ok(b.frames.length > 0, 'the working face moves on its own');
  assert.equal(b.parts.backlight, 255);
  assert.equal(b.core._sim_parts(), 0, 'parts are told once, until one changes');
});

test("the face fills the AMOLED's panel", { skip }, async () => {
  const b = await board();
  b.send(WORKING);
  await b.run(300);
  assert.deepEqual([...new Set(b.frames.map(String))], ['502,410']);
});

// Boards side by side (the page's ?boards=…) each say their own id.
test('boards side by side differ: each its own id', { skip }, async () => {
  const left = await board({ BOOP_SIM_ID: 'b00p-left' }), right = await board({ BOOP_SIM_ID: 'b00p-right' });
  const [l, r] = [await left.request({ t: 'hello' }), await right.request({ t: 'hello' })];
  assert.deepEqual([l.id, r.id], ['b00p-left', 'b00p-right']);
  assert.equal((await (await board()).request({ t: 'hello' })).id, 'b00p-0000', 'the id with none given');
});

test('a touch is a tap however soon it lifts, and power-on is a new boot', { skip }, async () => {
  const b = await board();
  const first = (await b.request({ t: 'hello' })).boot;
  b.send(WORKING);
  await b.run(200);
  // A click on the body, off the nose (a boop there is a gesture): down and
  // up before the board has looked once.
  b.input('touch 160 100');
  b.input('release');
  await b.run(400);
  assert.ok(b.lines.some(m => m.t === 'ev' && m.kind === 'tap'));
  b.input('boot 1');
  await b.run(1200);
  b.input('boot 0');
  await b.run(300);
  const kinds = b.lines.filter(m => m.t === 'ev').map(m => m.kind);
  assert.ok(kinds.includes('talk_on') && kinds.includes('talk_off'), 'BOOT held is talking');
  b.power(true);
  b.lines.length = 0;
  const second = (await b.request({ t: 'hello' })).boot;
  assert.ok(first && second && first !== second);
  assert.equal(b.lines.filter(m => m.t === 'ev').length, 0, 'nothing of the board before is left');
});

test('the motion sensor: a shake is a gesture, and face down and up again', { skip }, async () => {
  const b = await board();
  b.send(QUIET);
  b.input('motion 0 0 1000');
  await b.run(1300);
  for (const az of [1700, 300, 1700, 300, 1700, 300]) { b.input(`motion 0 0 ${az}`); await b.run(60); }
  b.input('motion 0 0 1000');
  await b.run(2000);
  b.input('motion 0 0 -1000');
  await b.run(1400);
  b.input('motion 0 0 1000');
  await b.run(300);
  const did = b.lines.filter(m => m.t === 'ev' && m.kind === 'gesture').map(m => m.did);
  assert.deepEqual(did, ['dizzy', 'facedown', 'peekaboo']);
});

// The board in a hand (`Hand`), as Boop's body on the screen and the page's
// motion buttons move it: each move is one the board's own motion sensor
// names, at a page's pace and at the body's on the screen (desk.html), and
// a move while it lies on its face reads the other way up, so it's never
// taken for turning it back.
for (const pace of [4, 33]) {
  test(`a hand's moves are the board's own gestures, a pass every ${pace} ms`, { skip }, async t => {
    globalThis.ImageData ??= class { constructor(w, h) { Object.assign(this, { width: w, height: h, data: new Uint8ClampedArray(w * h * 4) }); } };
    const { Board, Hand } = await import(path.join(dist, 'boop-simulator.js'));
    const b = await Board.make(), hand = new Hand(b), did = [];
    b.pace = pace;
    b.addEventListener('line', e => {
      const m = JSON.parse(e.detail);
      if (m.t === 'ev' && m.kind === 'gesture') did.push(m.did);
    });
    const after = async (ms, ...gestures) => { await sleep(ms); assert.deepEqual(did.splice(0), gestures); };
    t.after(() => b.power(false));
    b.power(true);
    b.send(JSON.stringify(QUIET));
    await after(1800);  // flat on the desk, and still long enough to feel a move
    hand.thump();
    await after(900, 'startle');  // and past the time a jolt could still begin a shake
    hand.pickUp();
    await after(700, 'pickup');
    hand.shake();
    await after(900, 'dizzy');
    await after(1800);  // held is never still: it isn't put down
    assert.ok(hand.held);
    hand.putDown();
    await after(2000, 'putdown');
    hand.face(true);
    await after(1400, 'facedown');
    hand.thump();
    await after(600, 'startle');  // a knock on its back is a thump, not turning it up
    assert.ok(hand.down);
    hand.face(false);
    await after(400, 'peekaboo');
    // Powered on again it lies flat and still, whatever the hand was doing.
    hand.pickUp();
    hand.face(true);
    b.power(true);
    assert.deepEqual([hand.held, hand.down], [false, false]);
  });
}

// The AMOLED board: its motion sensor there from power-on, flat on the
// desk, and a finger's lift ending its touch at once, as the touch chip reports it.
test('the board is the AMOLED: a motion sensor, a lift ends a touch', { skip }, async () => {
  const b = await board();
  b.send(QUIET);
  await b.run(100);
  assert.ok('backlight' in b.parts);
  assert.deepEqual((await b.request({ t: 'dbg.state' })).imu, [0, 0, 1000], 'flat on the desk, untouched');
  b.input('touch 60 120');
  await b.run(200);
  assert.equal((await b.request({ t: 'dbg.state' })).touch.down, true);
  b.input('release');
  await b.run(10);
  const touch = (await b.request({ t: 'dbg.state' }, 10)).touch;
  assert.deepEqual([touch.down, touch.lifts], [false, 1], 'let go is lifted, so the touch ends on the next look');
});

test('a line plays for as long as its samples last, from the card in the slot', { skip: needsVoice }, async () => {
  const b = await board();
  await b.run(20);
  assert.equal(b.parts.card, 'no card');
  b.insert(readFileSync(voice));
  b.send(QUIET);
  await b.run(200);
  assert.equal(b.parts.card, 'ok');
  assert.equal(b.core._sim_sound(), 0, 'silence is no chunk');
  b.send(GO);
  await b.run(100);
  assert.ok(await b.listen() > 4, 'the line made sound');
  const out = (await b.request({ t: 'dbg.state' })).audio.out;
  assert.equal(out.lines, 1);
  assert.ok(out.out_ms > 100);
  // Pins the browser's output time: the chunks' own, so exactly the line's.
  assert.ok(Math.abs(out.wall_ms / out.out_ms - 1) < 0.1);
  // The card stays in its slot through a reset, and out once it's taken out.
  b.power(true);
  await b.run(20);
  assert.equal(b.parts.card, 'ok');
  b.input('card out');
  b.power(true);
  await b.run(20);
  assert.equal(b.parts.card, 'no card');
  b.input('card in');
  await b.run(20);
  assert.equal(b.parts.card, 'ok');
});

// A card in or out is another voice, or none, so the board says its hello
// again to the host it heard, as after dbg.card: a host that asked before
// the card went in learns its voice.
test('a card in or out says the hello again, with its voice', { skip: needsVoice }, async () => {
  const b = await board();
  const first = await b.request({ t: 'hello' });
  assert.equal(first.voice, 'none', 'no card yet');
  const before = b.lines.length;
  b.insert(readFileSync(voice));
  await b.run(200);
  const again = b.lines.slice(before).filter(m => m.t === 'hello').pop();
  assert.ok(again && again.voice !== 'none', `the new hello names the voice: ${JSON.stringify(again)}`);
  const out = b.lines.length;
  b.input('card out');
  await b.run(200);
  assert.equal(b.lines.slice(out).filter(m => m.t === 'hello').pop()?.voice, 'none', 'and out again, none');
});

test('the cable carries whole lines both ways, long ones too', { skip }, async t => {
  const dir = mkdtempSync(path.join(tmpdir(), 'bsim-'));
  const socket = path.join(dir, 'usb.sock'), port = 18206 + Math.floor(Math.random() * 1000);
  const server = spawn('python3', [path.join(repo, 'simulator/web/serve.py'), '--port', String(port), '--socket', socket, '--dist', dist]);
  t.after(() => server.kill());
  for (let i = 0; i < 100 && !existsSync(socket); i++) await sleep(50);
  // The page's end, and a tool's.
  const page = new WebSocket(`ws://127.0.0.1:${port}/usb`);
  await new Promise((ok, no) => { page.onopen = ok; page.onerror = no; });
  const tool = net.connect(socket);
  await new Promise(ok => tool.on('connect', ok));
  await sleep(100);
  const heardByPage = [], heardByTool = [];
  page.onmessage = e => heardByPage.push(String(e.data));
  let buffer = '';
  tool.on('data', d => { buffer += d; for (let i; (i = buffer.indexOf('\n')) >= 0; buffer = buffer.slice(i + 1)) heardByTool.push(buffer.slice(0, i)); });
  tool.write('{"t":"hello"}\n{"t":"dbg.ping"}\n');
  const long = 'x'.repeat(900_000);  // a native screenshot's line
  page.send('{"t":"hello","app":"boop"}');
  page.send(long);
  for (let i = 0; i < 100 && (heardByPage.length < 2 || heardByTool.length < 2); i++) await sleep(50);
  assert.deepEqual(heardByPage, ['{"t":"hello"}', '{"t":"dbg.ping"}']);
  assert.equal(heardByTool[0], '{"t":"hello","app":"boop"}');
  assert.equal(heardByTool[1], long);
  page.close();
  tool.destroy();
});

// A board that comes or goes hangs up on the cable's clients, as a board
// that restarts drops its Bluetooth link: the app connects again and greets
// the board that's there now, rather than wait for its next heartbeat. The
// page plugs its cable in afresh at every power-on and reset.
test('a board plugged in or out hangs up on the clients', { skip }, async t => {
  const dir = mkdtempSync(path.join(tmpdir(), 'bsim-'));
  const socket = path.join(dir, 'usb.sock'), port = 18206 + Math.floor(Math.random() * 1000);
  const server = spawn('python3', [path.join(repo, 'simulator/web/serve.py'), '--port', String(port), '--socket', socket, '--dist', dist]);
  t.after(() => server.kill());
  for (let i = 0; i < 100 && !existsSync(socket); i++) await sleep(50);
  const plug = async () => {
    const page = new WebSocket(`ws://127.0.0.1:${port}/usb`);
    await new Promise((ok, no) => { page.onopen = ok; page.onerror = no; });
    return page;
  };
  const connect = async () => {
    const tool = net.connect(socket);
    await new Promise(ok => tool.on('connect', ok));
    tool.hungUp = false;
    tool.on('close', () => { tool.hungUp = true; });
    tool.on('error', () => {});
    return tool;
  };
  const first = await plug();
  await sleep(100);
  const tool = await connect();
  await sleep(200);
  assert.equal(tool.hungUp, false, 'a client stays while the board does');
  const second = await plug();
  for (let i = 0; i < 40 && !tool.hungUp; i++) await sleep(25);
  assert.ok(tool.hungUp, 'a new board hangs up on it');
  first.close();
  await sleep(200);
  const again = await connect();
  await sleep(200);
  assert.equal(again.hungUp, false, 'an older page leaving is no board leaving');
  second.close();
  for (let i = 0; i < 40 && !again.hungUp; i++) await sleep(25);
  assert.ok(again.hungUp, 'the board unplugged hangs up on it');
  again.destroy();
});

// Pins the cable's bridge rules (linkkit/SPEC.md §8, §9): a client 4 MB
// behind is dropped without stalling the rest, and a client's line over
// 512 bytes is dropped whole.
test('the cable never waits on a client, and drops a line too long for the board', { skip }, async t => {
  const dir = mkdtempSync(path.join(tmpdir(), 'bsim-'));
  const socket = path.join(dir, 'usb.sock'), port = 18206 + Math.floor(Math.random() * 1000);
  const server = spawn('python3', [path.join(repo, 'simulator/web/serve.py'), '--port', String(port), '--socket', socket, '--dist', dist]);
  t.after(() => server.kill());
  for (let i = 0; i < 100 && !existsSync(socket); i++) await sleep(50);
  const page = new WebSocket(`ws://127.0.0.1:${port}/usb`);
  await new Promise((ok, no) => { page.onopen = ok; page.onerror = no; });
  const heardByPage = [];
  page.onmessage = e => heardByPage.push(String(e.data));
  const connect = async () => { const s = net.connect(socket); await new Promise(ok => s.on('connect', ok)); return s; };
  const stuck = await connect(), tool = await connect();
  stuck.pause();  // stops reading
  let closed = false;
  stuck.on('close', () => { closed = true; });
  let heard = 0;
  tool.on('data', d => { heard += d.length; });
  await sleep(100);
  const line = 'y'.repeat(900_000);
  for (let n = 1; n <= 8; n++) {  // 7.2 MB in all: far past 4 MB, at the pace the reading client takes it
    page.send(line);
    for (let i = 0; i < 100 && heard < n * 900_001; i++) await sleep(20);
  }
  assert.equal(heard, 8 * 900_001, 'the reading client hears every line');
  stuck.resume();
  for (let i = 0; i < 100 && !closed; i++) await sleep(50);
  assert.ok(closed, 'the client that stopped reading was dropped');
  tool.write('{"t":"' + 'z'.repeat(600) + '"}\n{"t":"hello"}\n');
  for (let i = 0; i < 100 && heardByPage.length < 1; i++) await sleep(50);
  await sleep(100);
  assert.deepEqual(heardByPage, ['{"t":"hello"}']);
  page.close();
  tool.destroy();
  stuck.destroy();
});

// /board asks the page's board for dbg.state, as a tool on the cable would,
// and the tools hear the reply too; with no board it says so. The Character
// Studio is served beside the page, and nothing outside characters/; the
// page's files again at /simulator/, as the studio's own server has them.
// Needs no build: an empty dist and a page that answers by itself.
test('the board says what it shows, and the studio is beside it', async t => {
  const dir = mkdtempSync(path.join(tmpdir(), 'bsim-'));
  const socket = path.join(dir, 'usb.sock'), port = 18206 + Math.floor(Math.random() * 1000);
  const empty = path.join(dir, 'dist');
  execFileSync('mkdir', [empty]);
  writeFileSync(path.join(empty, 'boop-sim.wasm'), '');
  const server = spawn('python3', [path.join(repo, 'simulator/web/serve.py'), '--port', String(port), '--socket', socket, '--dist', empty]);
  t.after(() => server.kill());
  for (let i = 0; i < 100 && !existsSync(socket); i++) await sleep(50);
  const url = `http://127.0.0.1:${port}`;
  assert.equal(await (await fetch(`${url}/board`)).json(), null, 'no page, no board');
  const studio = await fetch(`${url}/characters/studio/`);
  assert.equal(studio.status, 200);
  assert.match(await studio.text(), /Character Studio/);
  assert.equal((await fetch(`${url}/simulator/boop-sim.wasm`)).status, 200, 'the page again at /simulator/, where the studio finds the board');
  // Sent as it is: fetch would tidy the .. away first.
  const raw = await new Promise(ok => { let got = ''; const c = net.connect(port, '127.0.0.1', () => c.write('GET /characters/../Package.swift HTTP/1.0\r\n\r\n'));
    c.on('data', d => { got += d; }); c.on('close', () => ok(got)); });
  assert.match(raw, /^HTTP\/1\.0 404/, 'nothing outside characters/');
  const said = '{"t":"dbg.state","screen":"face","base":"working","act":"terminal","mood":"grumpy","look_variant":2,"moment":null,"expr":null}';
  const page = new WebSocket(`ws://127.0.0.1:${port}/usb`);
  await new Promise((ok, no) => { page.onopen = ok; page.onerror = no; });
  const asked = [];
  page.onmessage = e => { asked.push(String(e.data)); page.send('{"t":"ev","k":"tap"}'); page.send(said); };
  const tool = net.connect(socket);
  await new Promise(ok => tool.on('connect', ok));
  let heard = '';
  tool.on('data', d => { heard += d; });
  await sleep(100);
  const reply = await fetch(`${url}/board`);
  assert.equal(reply.status, 200);
  assert.deepEqual(await reply.json(), JSON.parse(said), 'the dbg.state, not the line before it');
  assert.deepEqual(asked, ['{"t":"dbg.state"}']);
  for (let i = 0; i < 50 && !heard.includes('dbg.state'); i++) await sleep(20);
  assert.ok(heard.includes(said), 'a tool on the cable hears the reply, as on a bridge');
  page.close();
  tool.destroy();
});

// serve.py --cable NAME=SOCKET, once for each board: each page's cable at
// /usb/NAME leads to its own socket and no other's, and there's no /usb.
test('several cables, each its own board and socket', { skip }, async t => {
  const dir = mkdtempSync(path.join(tmpdir(), 'bsim-'));
  const sockets = { left: path.join(dir, 'l.sock'), right: path.join(dir, 'r.sock') };
  const port = 19206 + Math.floor(Math.random() * 1000);
  const server = spawn('python3', [path.join(repo, 'simulator/web/serve.py'), '--port', String(port), '--dist', dist,
    ...Object.entries(sockets).flatMap(([name, socket]) => ['--cable', `${name}=${socket}`])]);
  t.after(() => server.kill());
  for (let i = 0; i < 100 && !Object.values(sockets).every(existsSync); i++) await sleep(50);
  const ends = {};
  for (const [name, socket] of Object.entries(sockets)) {
    const page = new WebSocket(`ws://127.0.0.1:${port}/usb/${name}`);
    await new Promise((ok, no) => { page.onopen = ok; page.onerror = no; });
    const tool = net.connect(socket);
    await new Promise(ok => tool.on('connect', ok));
    const end = ends[name] = { page, tool, heardByPage: [], heardByTool: [] };
    page.onmessage = e => end.heardByPage.push(String(e.data));
    tool.on('data', d => end.heardByTool.push(...String(d).split('\n').filter(Boolean)));
  }
  await sleep(100);
  for (const name of Object.keys(sockets)) {
    ends[name].tool.write(`{"t":"to ${name}"}\n`);
    ends[name].page.send(`{"t":"from ${name}"}`);
  }
  for (let i = 0; i < 100 && !Object.values(ends).every(e => e.heardByPage.length && e.heardByTool.length); i++) await sleep(50);
  await sleep(100);
  for (const name of Object.keys(sockets)) {
    assert.deepEqual(ends[name].heardByPage, [`{"t":"to ${name}"}`]);
    assert.deepEqual(ends[name].heardByTool, [`{"t":"from ${name}"}`]);
  }
  const plain = new WebSocket(`ws://127.0.0.1:${port}/usb`);
  assert.equal(await new Promise(ok => { plain.onopen = () => ok('open'); plain.onerror = () => ok('refused'); }), 'refused');
  for (const end of Object.values(ends)) { end.page.close(); end.tool.destroy(); }
});

// A demo's stroke and tickle, as the page replays them, are the gestures
// the board's own touch code names: a recording shows what it says.
test("a demo's stroke and tickle are the board's own gestures", { skip }, async () => {
  const { STROKE, TICKLE } = await import(path.join(dist, 'boop-simulator.js'));
  for (const [name, points] of [['stroke', STROKE], ['tickle', TICKLE]]) {
    const b = await board();
    b.send(WORKING);
    await b.run(200);
    for (const [x, y] of points) { b.input(`touch ${x} ${y}`); await b.run(60); }
    b.input('release');
    await b.run(400);
    const gestures = b.lines.filter(m => m.t === 'ev' && m.kind === 'gesture').map(m => m.did);
    assert.deepEqual(gestures, [name], name);
  }
});

test('a recording plays into the board in order, and knows nothing of what its lines mean', { skip }, async () => {
  const { DemoPlayer } = await import(path.join(dist, 'boop-simulator.js'));
  const recording = {
    version: 1, character: 'boop', name: 'Pip', face: 'gel', length: 0.4, takes: ['t.go'],
    events: [
      { at: 0, line: '{"t":"state","base":"working"}' },
      { at: 0.05, cause: { kind: 'prompt', text: 'You ask Claude: “Fix it”' } },
      { at: 0.1, line: '{"t":"do","id":2,"name":"react"}', effect: 'Pip makes an excited face and says “Go”' },
      { at: 0.15, cause: { kind: 'tap', text: 'You poke Pip' }, input: 'tap' },
      { at: 0.2, line: '{"t":"anything","the":"app sends"}' },
    ],
  };
  const did = [];
  const fake = { send: line => did.push(['line', JSON.parse(line).t]), touch: (x, y) => did.push(['touch', x, y]), release: () => did.push(['release']) };
  const player = new DemoPlayer(fake, recording);
  const told = [];
  for (const kind of ['cause', 'effect']) player.addEventListener(kind, e => told.push(kind === 'cause' ? e.detail.text : e.detail));
  const ended = new Promise(ok => player.addEventListener('end', ok));
  player.play();
  await ended;
  player.stop();
  assert.deepEqual(did, [['line', 'state'], ['line', 'do'], ['touch', 160, 100], ['release'], ['line', 'anything']]);
  assert.deepEqual(told, ['You ask Claude: “Fix it”', 'Pip makes an excited face and says “Go”', 'You poke Pip']);
  assert.ok(player.ended && !player.playing);
  assert.throws(() => new DemoPlayer(fake, { ...recording, version: 2 }), /version 2/);
});

test('a voice file cut down to a demo is one the board plays from', { skip: needsVoice }, async () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'bsim-voice-'));
  const recording = path.join(dir, 'demo.json'), small = path.join(dir, 'voice.bin');
  writeFileSync(recording, JSON.stringify({ takes: ['word.success.done__happy', 'nonverbal.frustration.tsk__sad'] }));
  const cut = spawn('python3', [path.join(repo, 'simulator/tools/voice_subset.py'), recording, '--out', small]);
  assert.equal(await new Promise(ok => cut.on('exit', ok)), 0);
  assert.ok(statSync(small).size < 200_000, 'two takes, not the whole voice');
  const whole = await board();
  whole.insert(readFileSync(voice));
  const b = await board();
  b.insert(readFileSync(small));
  assert.equal((await b.request({ t: 'hello' })).voice, (await whole.request({ t: 'hello' })).voice, 'the same voice, by its version');
  b.send(QUIET);
  b.send({ ...GO, args: { say: { take: 'nonverbal.frustration.tsk__sad' } } });
  await b.run(150);
  assert.ok(await b.listen() > 2, 'it says a take the small pack has');
});
