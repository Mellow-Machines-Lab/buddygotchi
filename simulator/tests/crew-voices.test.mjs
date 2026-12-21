import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { CrewWindow, Desks } from '../web/crew.js';

const dist = process.env.BOOP_CREW_DIST || fileURLToPath(new URL('../web/dist/', import.meta.url));
const skip = existsSync(join(dist, 'work.bin')) ? false : 'build the desk simulator first';
const { WorkVoices, workBank } = await import(process.env.BOOP_CREW_DIST
  ? pathToFileURL(join(dist, 'crew-voices.js')) : '../web/crew-voices.js');
const index = !skip && JSON.parse(readFileSync(join(dist, 'work.json')));
const bytes = !skip && Uint8Array.from(readFileSync(join(dist, 'work.bin'))).buffer;
const {render} = createRequire(import.meta.url)('../../characters/boop/design/slime-blob/sound/sfx.js');
const bank = !skip && workBank(index, bytes, render);
const audio = {createBuffer(channels, length, rate) {
  assert.equal(channels, 1);
  assert.equal(rate, 22050);
  const data = new Float32Array(length);
  return {getChannelData: () => data};
}};
const row = (id, workKind) => ({id, workKind, status:'working', act:'working'});
const crew = rows => ({soundingDesks: () => rows, workVolume: 3, mood: 'focused'});

test('all work kinds share the expressive bank, only a rare opener has words', {skip}, () => {
  assert.deepEqual([...bank.kinds].sort(), ['analyzing','building','coding','deploying','designing',
    'planning','reading','researching','testing','working','writing']);
  assert.throws(() => workBank({...index, version:'wrong'}, bytes));
  assert.throws(() => workBank({...index, kinds:null}, bytes));
  assert.throws(() => workBank(index, bytes.slice(0, -1)));
  for (const [id,[group]] of Object.entries(index.routes)) {
    if (group === 'start') continue;
    assert.ok(id.startsWith('nonverbal.') || id.startsWith('word.mix.win.en002__') ||
      id.startsWith('sentence.globe.upset.zh001__'), id);
  }
  for (const [group, takes] of bank.takes) {
    const words = new Set(takes.map(t => t.text));
    for (const t of takes) assert.ok(t.pcm.some(x => Math.abs(x - 128) > 40), t.text);
    if (group === 'start') assert.deepEqual([...words], ['On it!']);
    else assert.ok(words.size >= 5);
  }
  const vrooms = bank.takes.get('play').filter(t => t.text === 'Vroom vroom!');
  assert.equal(vrooms.length, 3);
  assert.notDeepEqual(vrooms[0].pcm, vrooms[1].pcm);
  for (const t of vrooms) {
    assert.ok(t.pcm.some(x => x > 150));
    assert.ok(t.pcm.every(x => x > 0 && x < 255));
    assert.equal(t.pcm[0], 128);
    assert.equal(t.pcm.at(-1), 128);
  }
  for (const kind of bank.kinds) {
    const v = new WorkVoices(bank, () => .5), w = crew([row(1,kind)]);
    for (let now = 0; now < 22000; now += 500)
      assert.equal(v.buffer(w, now, audio, 512, 22050, null), null);
    const clip = v.buffer(w, 22000, audio, 2048, 22050, null);
    assert.equal(v.playing[0].group, 'focus');
    assert.ok(clip.getChannelData(0).some(x => Math.abs(x) > .001));
  }
});

test('feelings shape sounds and override bright faces and the occasional opener', {skip}, () => {
  const v = new WorkVoices(bank, () => .5);
  assert.equal(v.expression('happy', {}, false), 'happy');
  assert.equal(v.expression('mischievous', {playful:1}, false), 'play');
  assert.equal(v.expression('happy', {tense:.5}, true), 'focus');
  assert.equal(v.expression('happy', {tired:.5}, true), 'sad');
  assert.equal(v.expression('angry', {}, true), 'cross');
  assert.equal(v.expression('proud', {cross:.5}, true), 'cross');
  assert.equal(v.expression('proud', {sad:.5,cross:.5}, true), 'sad');
  v.random = () => 0;
  for (const id of [1,2,1]) {
    if (id === 2 || !v.playing.length) v.newcomers.add(id);
    const now = v.playing.length * 150000;
    v.start({...row(id,'working'), since:now - 16000}, now, 'focused', false);
  }
  assert.deepEqual(v.playing.map(x => x.group), ['start','play','play']);
});

test('returning to quiet work cannot fire a fresh opener', {skip}, () => {
  const w = crew([{...row(1,'designing'), since:0}]), v = new WorkVoices(bank, () => 0);
  for (let now = 60000; now <= 76000; now += 500) v.buffer(w, now, audio, 512, 22050, null);
  assert.equal(v.playing.length, 1);
  assert.notEqual(v.playing[0].group, 'start');
});

test('a fresh snag belongs to its desk, yields to alerts, and expires without replay', {skip}, () => {
  const desks = new Desks(), rows = [row(1,'coding'), row(2,'testing')];
  const w = {soundingDesks: () => desks.rows, workVolume:3, mood:'happy'};
  const v = new WorkVoices(bank, () => .6);
  const tick = (ms, sink = audio) => {
    desks.apply(rows, ms, ms + 50000);
    return v.buffer(w, ms, sink, 512, 22050, null);
  };
  tick(0);
  rows[1].setbackAt = 50100;
  assert.equal(tick(200), null);
  assert.equal(tick(500,null), null);
  assert.ok(tick(600));
  assert.equal(v.playing[0].id, 2);
  assert.equal(v.playing[0].group, 'snag');
  assert.equal(v.playing[0].pair, false);
  tick(700,null);
  rows[0].setbackAt = 50700;
  assert.equal(tick(1200), null, 'room cooldown');
  v.next = 0;
  delete rows[0].setbackAt;
  assert.equal(tick(1250), null, 'same failure does not repeat');
  rows[0].setbackAt = 45500;
  assert.equal(tick(1300), null, 'late snapshot');
  rows[0].setbackAt = 51700;
  assert.equal(tick(3000), null, 'wake');
  assert.equal(tick(3500), null);
});

test('the speaker drops stale, interrupted and hidden speech and never fills a foreground buffer', {skip}, () => {
  const w = Object.assign(Object.create(CrewWindow.prototype), {
    backlight:255, live:new Desks(), moments:new Map(), reduced:{matches:false}
  });
  const rows = [row(1, 'coding'), row(2, 'chat'), row(3, ''), {...row(4, 'testing'), status:'done'}];
  w.state(JSON.stringify({t:'state', base:'working', busy:3, vol:3}));
  w.update({rows, workSoundsAllowed:true}, true);
  const v = new WorkVoices(bank, () => 0);
  const tick = (ms, a = audio) => v.buffer(w, w.stateAt + ms, a, 512, 22050, null);
  for (let ms = 0; ms < 16000; ms += 500) assert.equal(tick(ms), null);
  assert.deepEqual([...v.desks.keys()], [1]);
  assert.ok(tick(16000));
  assert.equal(tick(16025, null), null);
  assert.equal(tick(16050), null);
  let now = 17000;
  for (const stop of [
    () => { w.live.pinned = w.live.focus = 2; },
    () => { w.attention = 9; }, () => { w.listening = true; },
    () => { w.workSoundsAllowed = false; }, () => { w.workVolume = 0; },
    () => { w.live.rows[0].workKind = 'researching'; },
  ]) {
    w.live.pinned = null;
    Object.assign(w, {attention:null, listening:false, workSoundsAllowed:true, workVolume:3});
    v.next = 0; v.desks.set(1, 0);
    assert.ok(tick(now));
    stop();
    assert.equal(tick(now + 30), null);
    assert.equal(v.playing.length, 0);
    now += 100;
  }
  assert.equal(tick(30000), null);
  assert.equal(v.desks.size, 0);
});

test('ten minutes per room, fair starts, varied lines, no third speaker or overlap beyond 140 ms', {skip}, t => {
  for (const size of [1,2,9]) {
    let seed = 47;
    const v = new WorkVoices(bank, () => ((seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 2**32));
    const rows = Array.from({length:size}, (_, i) => row(i, 'writing'));
    const w = crew(rows), last = new Map(), recent = [];
    let starts = 0, pairs = 0, max = 0, room = -Infinity, previous;
    for (let ms = 0; ms < 600000; ms += 40) {
      const tail = v.playing[0], left = tail ? tail.take.pcm.length * 2 - tail.at : 0;
      const out = v.buffer(w, ms, audio, 882, 22050, null);
      if (out) assert.ok(out.getChannelData(0).every(x => Number.isFinite(x) && Math.abs(x) <= .25));
      assert.ok(v.playing.length <= 2);
      const voice = v.playing.at(-1);
      if (!voice || voice === previous) continue;
      starts++;
      assert.ok(!recent.includes(voice.take.text));
      recent.unshift(voice.take.text);
      recent.length = Math.min(4, recent.length);
      if (last.has(voice.id)) assert.ok(ms - last.get(voice.id) >= 75000);
      if (ms - room < 24000) {
        assert.ok(left > 0 && left <= .14 * 22050 && previous.pair && !voice.pair);
        assert.notEqual(voice.id, previous.id);
        max = Math.max(max, left / 22.05);
        pairs++;
      }
      previous = voice;
      last.set(voice.id, room = ms);
    }
    assert.equal(last.size, size);
    assert.ok(starts >= 4 && starts <= 32);
    if (size === 1) assert.ok(starts <= 8);
    if (size === 9) assert.ok(pairs > 0);
    t.diagnostic(size + ' desks, ' + starts + ' lines, ' + pairs + ' pairs, longest overlap ' + max.toFixed(1) + ' ms');
  }
});

test('installed board routes one full line to the audio output and immediately yields to Needs You', {skip}, async t => {
  const at = file => pathToFileURL(join(dist, file));
  const {Board} = await import(at('boop-simulator.js'));
  const {CrewWindow, Desks} = await import(at('crew.js'));
  const {DesktopKeys} = await import(at('crew-keys.js'));
  const board = await Board.make();
  const w = Object.assign(Object.create(CrewWindow.prototype), {
    backlight:255, live:new Desks(), moments:new Map(), reduced:{matches:false}
  });
  let ticks, time = 0, completed = 0, spokenSamples = 0;
  const v = new WorkVoices(bank, () => 0, () => completed++);
  const keys = new DesktopKeys(() => ({data:new Float32Array(0)}));
  // A deterministic clock and silent sink. Use the real WASM board,
  // page gates, PCM and speaker. No simulator window or system audio.
  const old = {AudioContext:globalThis.AudioContext, ImageData:globalThis.ImageData};
  t.after(() => { board.power(false); Object.assign(globalThis,old); });
  t.mock.method(globalThis, 'setInterval', fn => { ticks = fn; });
  t.mock.method(performance, 'now', () => time);
  globalThis.ImageData = class {
    constructor(width,height) { Object.assign(this,{width,height,data:new Uint8Array(width*height*4)}); }
  };
  globalThis.AudioContext = class {
    get currentTime() { return time / 1000; }
    resume() { this.state = 'running'; }
    suspend() { this.state = 'suspended'; }
    createBuffer = audio.createBuffer;
    createBufferSource() {
      return {connect() {}, start() {
        if (v.playing.length) spokenSamples += this.buffer.getChannelData(0).filter(x => Math.abs(x) > .01).length;
      }};
    }
  };
  board.addEventListener('parts', e => { w.backlight = e.detail.backlight; });
  board.addEventListener('line', e => w.event(e.detail));
  board.backgroundSound = (a, n, rate) => {
    return v.buffer(w, time, a, n, rate, keys.buffer(w, time, a, n, rate));
  };
  board.power(true);
  await board.unmute();
  const state = {t:'state',base:'working',act:'tool_use',busy:1,mood:'calm',vol:3,when:['day']};
  const send = msg => { w.state(JSON.stringify(msg)); board.send(msg); };
  send(state);
  w.update({rows:[row(1,'reading')], workSoundsAllowed:true}, true);
  for (; time < 18500; time += 33) ticks();
  assert.equal(completed, 1);
  assert.ok(spokenSamples > 1000);
  v.desks.set(1, 0); v.next = 0;
  ticks();
  assert.equal(v.playing.length, 1);
  send({...state, attn:{id:42, agent:'codex', project:'Testing', kind:'question'}});
  for (time += 33; time < 19000; time += 33) ticks();
  assert.equal(v.playing.length, 0);
  assert.equal(v.desks.size, 0);
});
