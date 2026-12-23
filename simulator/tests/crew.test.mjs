import assert from 'node:assert/strict';
import { test } from 'node:test';
import { CrewWindow, Desks, fit } from '../web/crew.js';

const work = n => Array.from({ length: n }, (_, i) =>
  ({ id: 100 + i, title: 'Research', client: 'codex', status: 'working', act: 'working', kind: '', request: 0 }));
const wait = (row, request, kind = 'question') => ({ ...row, status: 'waiting', request, kind });
const finish = (row, status = 'done') => ({ ...row, status, request: 0 });
const page = () => Object.assign(Object.create(CrewWindow.prototype), {
  live: new Desks(), backlight: 255, moments: new Map(), reduced: {matches:false}
});

test('work voices follow only the Mac’s front agent while it works', () => {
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
  assert.deepEqual(heard(), [], 'a front agent that finished is silent');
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
  w.reset(); assert.deepEqual(heard(), []);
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
