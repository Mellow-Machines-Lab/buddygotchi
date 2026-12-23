import assert from 'node:assert/strict';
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
const bank = !skip && workBank(index, bytes);
const audio = {createBuffer(channels, length, rate) {
  assert.equal(channels, 1);
  assert.equal(rate, 22050);
  const data = new Float32Array(length);
  return {getChannelData: () => data};
}};
const row = (id, workKind) => ({id, workKind, status:'working', act:'working'});
const crew = rows => ({soundingDesks: () => rows, workVolume: 3, mood: 'focused'});

test('work bank pairs each phrase, covers all categories and rejects a mismatched or short pack', {skip}, () => {
  assert.deepEqual([...bank.takes.keys()].sort(), ['analyzing','building','coding','deploying','designing',
    'planning','reading','researching','testing','working','writing']);
  assert.throws(() => workBank({...index, version:'wrong'}, bytes));
  assert.throws(() => workBank(index, bytes.slice(0, -1)));
  for (const [kind, takes] of bank.takes) {
    const variants = delivery => takes.filter(t => t.delivery === delivery).map(t => t.text);
    assert.deepEqual(variants('calm'), variants('happy'));
    assert.ok(new Set(variants('happy')).size >= 3);
    for (const t of takes) assert.ok(t.pcm.some(x => Math.abs(x - 128) > 50));
    for (const mood of ['happy', 'focused']) {
      const mixer = new WorkVoices(bank, () => .5);
      const w = {...crew([row(1, kind)]), mood};
      for (let now = 0; now < 16500; now += 500)
        assert.equal(mixer.buffer(w, now, audio, 512, 22050, null), null);
      const clip = mixer.buffer(w, 16500, audio, 2048, 22050, null);
      assert.equal(mixer.playing[0].take.delivery, mood === 'happy' ? 'happy' : 'calm');
      assert.ok(clip.getChannelData(0).some(x => Math.abs(x) > .001));
    }
  }
});

test('a steady mood allows both deliveries, and feelings shift their odds without forcing one', {skip}, () => {
  const desk = row(1,'coding');
  function brightCount(mood, feelings) {
    const w = {...crew([desk]), mood, feelings};
    let bright = 0;
    for (let i=0; i<100; ++i) {
      const v = new WorkVoices(bank, () => (i + .5)/100);
      v.desks.set(1, 0);
      v.buffer(w, 0, audio, 512, 22050, null);
      if (v.playing[0].take.delivery === 'happy') bright++;
    }
    return bright;
  }
  const focused = brightCount('focused'), happy = brightCount('happy');
  const rested = brightCount('focused',{happy:1,playful:1,temperament:'cheeky'});
  const tired = brightCount('happy',{tired:1,tense:1,temperament:'grumpy'});
  assert.ok(focused > 0 && happy < 100 && focused < happy);
  assert.ok(rested > focused && rested < 100 && tired < happy && tired > 0);
  for (const mood of ['sad','wounded','annoyed','grumpy','angry'])
    assert.equal(brightCount(mood,{happy:1,playful:1}),0);
  assert.equal(brightCount('happy',{sad:.5}),0);
  assert.equal(brightCount('proud',{cross:.5}),0);
});

test('a partial bank still favors fresh words over an exact tone match', () => {
  const options = [{text:'One',delivery:'calm'}, {text:'Two',delivery:'happy'}];
  const v = new WorkVoices({takes:new Map([['coding',options]]),bright:new Set()}, () => .99);
  for (let i = 0; i < 4; ++i) v.start(row(i,'coding'),i*60000,'focused',false);
  assert.deepEqual(v.playing.map(v => v.take.text), ['One','Two','One','Two']);
});

test('the speaker drops stale, interrupted and hidden speech and never fills a foreground buffer', {skip}, () => {
  const w = Object.assign(Object.create(CrewWindow.prototype), {
    backlight:255, live:new Desks(), moments:new Map(), reduced:{matches:false}
  });
  const rows = [row(1, 'coding'), row(2, 'chat'), row(3, ''), {...row(4, 'testing'), status:'done'}];
  w.state(JSON.stringify({t:'state', base:'working', busy:3, vol:3}));
  w.update({rows, watched:1, workSoundsAllowed:true});
  const v = new WorkVoices(bank, () => 0);
  const tick = (ms, a = audio) => v.buffer(w, w.stateAt + ms, a, 512, 22050, null);
  for (let ms = 0; ms < 12000; ms += 500) assert.equal(tick(ms), null);
  assert.deepEqual([...v.desks.keys()], [1]);
  assert.ok(tick(12000));
  assert.equal(tick(12025, null), null);
  assert.equal(tick(12050), null);
  let now = 13000;
  for (const stop of [
    () => { w.watched = 2; },
    () => { w.attention = 9; }, () => { w.listening = true; },
    () => { w.workSoundsAllowed = false; }, () => { w.workVolume = 0; },
    () => { w.live.rows[0].workKind = 'researching'; },
  ]) {
    Object.assign(w, {watched:1, attention:null, listening:false, workSoundsAllowed:true, workVolume:3});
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

test('the recorded lines rest while live speech says the work lines, and the keys go on', {skip}, () => {
  const v = new WorkVoices(bank, () => .5), keys = {}, w = {...crew([row(1, 'coding')]), workVoices: false};
  for (let now = 0; now < 120000; now += 500) assert.equal(v.buffer(w, now, audio, 512, 22050, keys), keys);
  assert.equal(v.playing.length, 0);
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
      recent.length = Math.min(2, recent.length);
      if (last.has(voice.id)) assert.ok(ms - last.get(voice.id) >= 42000);
      if (ms - room < 10000) {
        assert.ok(left > 0 && left <= .14 * 22050 && previous.pair && !voice.pair);
        assert.notEqual(voice.id, previous.id);
        max = Math.max(max, left / 22.05);
        pairs++;
      }
      previous = voice;
      last.set(voice.id, room = ms);
    }
    assert.equal(last.size, size);
    assert.ok(starts >= 8 && starts <= 70);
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
  w.update({rows:[row(1,'reading')], watched:1, workSoundsAllowed:true});
  for (; time < 14500; time += 33) ticks();
  assert.equal(completed, 1);
  assert.ok(spokenSamples > 5000);
  v.desks.set(1, 0); v.next = 0;
  ticks();
  assert.equal(v.playing.length, 1);
  send({...state, attn:{id:42, agent:'codex', project:'Testing', kind:'question'}});
  for (time += 33; time < 15000; time += 33) ticks();
  assert.equal(v.playing.length, 0);
  assert.equal(v.desks.size, 0);
});
