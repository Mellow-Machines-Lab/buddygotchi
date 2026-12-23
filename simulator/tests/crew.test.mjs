import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createRequire } from 'node:module';
import { DesktopKeys } from '../web/crew-keys.js';
import { workPace } from '../web/crew-motion.js';
import { CrewWindow, Desks, fit } from '../web/crew.js';

const work = n => Array.from({ length: n }, (_, i) =>
  ({ id: 100 + i, title: 'Research', client: 'codex', status: 'working', act: 'working', kind: '', request: 0 }));
const wait = (row, request, kind = 'question') => ({ ...row, status: 'waiting', request, kind });
const finish = (row, status = 'done') => ({ ...row, status, request: 0 });
const page = () => Object.assign(Object.create(CrewWindow.prototype), {
  live: new Desks(), backlight: 255, moments: new Map(), reduced: {matches:false}
});

test('typing bursts follow the worker count, with gaps and occasional longer runs', () => {
  let previous = 0;
  for (const count of [1, 2, 3, 5, 9]) {
    const rows = work(count), pace = workPace(count), keys = new DesktopKeys();
    const hits = [], voices = new Map(), gaps = [];
    for (let now = 0; now < 60000; now += 33) {
      const hit = keys.contact(now % 2 ? [...rows].reverse() : rows, now * pace, now, pace);
      if (!hit) continue;
      if (voices.has(hit.id)) assert.equal(hit.voice, voices.get(hit.id));
      voices.set(hit.id, hit.voice);
      if (hits.length) gaps.push(now - hits.at(-1).now);
      hits.push({...hit, now});
    }
    assert.equal(new Set(voices.values()).size, count);
    assert.ok(hits.length > previous && hits.length < 600, count);
    previous = hits.length;
    assert.ok(Math.min(...gaps) >= 84 && Math.max(...gaps) < 1600);
    if (count === 1) {
      const runs = hits.filter(h => h.start);
      const intervals = runs.slice(1).map((h, i) => h.now - runs[i].now).sort((a,b) => a-b);
      const median = intervals[Math.floor(intervals.length / 2)];
      assert.ok(median >= 1000 && median <= 2100);
      assert.ok(intervals.some(ms => ms > 2400), 'a longer run');
    }
  }
});

test('each visible working desk has a key, even when row IDs collide modulo nine', () => {
  const rows = work(9).map((r, i) => ({...r, id: i * 9 + 1}));
  const keys = new DesktopKeys(), voices = new Set();
  for (let t = 0; t < 20000; t += 33) {
    const hit = keys.contact(rows, t * 1.6, t, 1.6);
    if (hit) voices.add(hit.voice);
  }
  assert.equal(voices.size, 9);
  const silent = [wait(rows[0],1), ...['done','failed','stopped'].map((v,i) => finish(rows[i+1],v)),
    ...['waiting','chat_waiting','chat_bored'].map((act,i) => ({...rows[i+4],act}))];
  for (let t = 20000; t < 30000; t += 33) assert.equal(keys.contact(silent, t * 1.6, t, 1.6), undefined);
  assert.equal(keys.desks.size, 0);
});

test('keys and work voices follow only the Mac’s front agent while it works', () => {
  const w = page();
  const rows = work(12);
  const state = changes => w.state(JSON.stringify({t:'state',base:'working',busy:1,vol:3,...changes}));
  const update = (list, allowed = true, watched = 100) =>
    w.update({rows:list,watched,workSoundsAllowed:allowed});
  const heard = () => w.soundingDesks(performance.now()).map(row => row.id);
  state(); update(rows.slice(0,1));
  assert.deepEqual(heard(), [100]);
  update(rows);
  assert.deepEqual(heard(), [100], 'never the other, unseen agents');
  update(rows, true, 105);
  assert.deepEqual(heard(), [105], 'the front agent moves, the sound moves with it');
  update(rows, true, null);
  assert.deepEqual(heard(), []);
  update([finish(rows[0]), ...rows.slice(1)]);
  assert.deepEqual(heard(), [], 'a front agent that finished has no keys');
  update(rows, false);
  assert.deepEqual(heard(), []);
  update(rows);
  for (const change of [{vol:0},{base:'asleep'},{busy:0},{list:[]},{when:['oncall']},
                         {attn:{id:4}},{card:{}},{show:{}}]) {
    state(change);
    assert.deepEqual(heard(), []);
  }
  state({pic:{},wact:{kind:'read'}});
  assert.deepEqual(heard(), [100], 'a live work picture still sounds like work');
  assert.equal(w.soundingDesks(performance.now())[0].act, 'working', 'the board’s act, not the roster’s');
  w.update({rows,watched:100,workSoundsAllowed:true,previewID:3}); assert.deepEqual(heard(), []); update(rows);
  w.faceDown = true; assert.deepEqual(heard(), []); w.faceDown = false;
  w.event('{"kind":"talk_on"}'); assert.deepEqual(heard(), []); w.event('{"kind":"talk_off"}');
  w.state('{"t":"do","id":4,"name":"react"}'); assert.deepEqual(heard(), []);
  w.event('{"kind":"ended","data":{"id":4}}'); assert.deepEqual(heard(), [100]);
  w.state('{"t":"do","id":5,"name":"call"}'); assert.deepEqual(heard(), [100], 'a work-stream call is routine');
  assert.deepEqual(w.soundingDesks(w.stateAt + 22000), []);
  update([rows[0], wait(rows[1],5)]);
  assert.deepEqual(heard(), []);
  update(rows); assert.equal(w.workVoices, true);
  w.update({rows,watched:100,workSoundsAllowed:true,workVoices:false});
  assert.equal(w.workVoices, false);
  assert.deepEqual(heard(), [100], 'the keys go on where live speech says the work lines');
  w.reset(); assert.deepEqual(heard(), []);
});

test('keyboard uses the gel recipe, honours volume and drops partial clicks on interruptions', () => {
  const { render } = createRequire(import.meta.url)('../../characters/boop/design/slime-blob/sound/sfx.js');
  const audio = { createBuffer(channels, n, rate) {
    assert.equal(channels, 1); assert.equal(rate, 22050);
    const mono = new Float32Array(n); return { getChannelData: () => mono };
  }};
  const rows = work(1);
  const crew = { soundingDesks: () => rows, live:{ pace:1, workTime:n=>n }, workVolume:3 };
  function first(vol) {
    const keys = new DesktopKeys(render);
    crew.workVolume = vol;
    for (let now = 0; now < 800; now += 24) {
      const hit = keys.buffer(crew, now, audio, 512, 22050);
      if (!hit) continue;
      const peak = Math.max(...hit.getChannelData(0).map(Math.abs));
      assert.ok(peak > 0 && peak < .3);
      assert.equal(keys.buffer(crew, now+24, null, 512, 22050), null);
      assert.equal(keys.buffer(crew, now+48, audio, 512, 22050), null);
      assert.equal(keys.buffer(crew, now+8000, audio, 512, 22050), null);
      return peak;
    }
    assert.fail('No keyboard sample');
  }
  assert.ok(Math.abs(first(3) * 2 - first(6)) < .000001);
});

test('work pace changes continuously with workers, ignoring results and requests', () => {
  const d = new Desks(), [a, b, c, e] = work(4);
  d.apply([a, wait(b,1), finish(c), finish(e,'failed')], 500);
  assert.equal(d.workTime(1500), 1000);
  d.apply([a,b], 1500);
  assert.equal(d.workTime(2500), 2250);
  d.apply([a,b,c,e], 2500);
  assert.equal(d.workTime(3500), 3850);
  d.apply([a,b,c], 3500);
  assert.equal(d.workTime(4500), 5100);
  d.apply([a], 4500);
  assert.equal(d.workTime(5500), 6100);
});

test('local feeling hints are clamped and cleared when an older snapshot arrives', () => {
  const w = page(), rows = work(2);
  w.update({rows,feelings:{cross:1.4,tense:-1,tired:Infinity,playful:.8,
    company:'1',temperament:'cheeky',extra:'private'}});
  assert.deepEqual(w.feelings,{happy:0,proud:0,focused:0,cross:1,sad:0,lonely:0,
    company:0,playful:.8,tired:0,tense:0,temperament:'cheeky'});
  w.update({rows,feelings:{temperament:'unknown'}});
  assert.equal(w.feelings.temperament,undefined);
  w.update({rows});
  assert.ok(Object.values(w.feelings).every(n=>n===0));
});

test('Mac listening ends on a real reply, explicit stop or timeout, never a nudge or unrelated ended', t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const w = page();
  const command = (id,name,args={}) => w.state(JSON.stringify({t:'do',id,name,args}));
  const start = () => command(11,'listening');
  w.state(JSON.stringify({t:'state',base:'working',attn:{id:78}}));
  start();
  assert.equal(w.listening,true);
  command(42,'react',{say:{},attn:78});
  w.event('{"kind":"ended","data":{"id":11}}'); w.expire(now);
  assert.equal(w.listening,true);
  command(12,'react',{say:{},reply:'yes'});
  assert.equal(w.listening,false);
  w.event('{"kind":"ended","data":{"id":12}}');
  start(); command(13,'stop_listening');
  assert.equal(w.listening,false);
  assert.equal(w.moments.size,0);
  start(); now = 40000; w.expire(now);
  assert.equal(w.listening,false);
  w.event('{"kind":"talk_on"}'); assert.equal(w.listening,true);
  w.event('{"kind":"talk_off"}');
  assert.equal(w.listening,false);
  assert.equal(w.replyUntil, now + 8000, 'the board waits a moment for the reply');
});

test('the agenda sign’s cut keeps whole graphemes and the ending', () => {
  const measure = s => Array.from(s).length * 10;
  assert.equal(fit('Short', 100, measure), 'Short');
  assert.equal(fit('Product review with the team', 100, measure), 'Product r…');
  assert.equal(fit('👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻', 60, s => [...new Intl.Segmenter().segment(s)].length * 10), '👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻…');
  assert.equal(fit('Long meeting name', 100, measure, ' 2'), 'Long me… 2');
});
