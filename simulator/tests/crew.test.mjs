import assert from 'node:assert/strict';
import { test } from 'node:test';
import { CrewWindow, Desks, fit } from '../web/crew.js';

const page = () => Object.assign(Object.create(CrewWindow.prototype), {
  live: new Desks(), backlight: 255, moments: new Map(), reduced: {matches:false}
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
