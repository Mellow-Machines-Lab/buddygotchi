import assert from 'node:assert/strict';
import { test } from 'node:test';
import { CrewWindow, Desks, captions, colors, deskPhase, examples, layout, pose, restPlate, titleLines } from '../web/crew.js';

const work = n => Array.from({ length: n }, (_, i) =>
  ({ id: 100 + i, title: 'Research', client: 'codex', status: 'working', kind: '', request: 0 }));
const wait = (row, request) => ({ ...row, status: 'waiting', request, kind: 'question' });
const finish = (row, status = 'done') => ({ ...row, status, request: 0 });

test('one real thread uses Boop, multiple desks return to it after a burst', () => {
  const d = new Desks(), [a,b] = work(2);
  d.apply([a], 0);
  assert.equal(d.multi, false);
  d.apply([a,b], 100);
  assert.equal(d.multi, true);
  d.apply([finish(b),finish(a)], 500);
  assert.deepEqual(d.rows.map(r => r.id), [100,101]);
  d.apply([finish(a)], 1200);
  assert.equal(d.multi, true);
  d.apply([a], 3000);
  assert.equal(d.multi, false);
  d.apply([], 5000);
  assert.equal(d.focus, null);
});

test('independent knocks keep seats and timing even as the first resolves', () => {
  const d = new Desks(), [a,b,c] = work(3);
  d.apply([a,b,c], 0);
  d.apply([wait(c,8),wait(a,9),b], 1000);
  assert.deepEqual(d.rows.map(r=>r.id), [100,101,102]);
  assert.equal(d.focus,c.id);
  assert.equal(d.rows[2].since, 1000);
  assert.equal(d.rows[0].since, 1250);
  d.apply([wait(a,9),b,c], 2100);
  assert.equal(d.focus, a.id);
  assert.equal(d.rows[0].since, 1250);
  assert.equal(pose(d.rows[0],2150,0,false),39);
  assert.equal(pose(d.rows[0],2450,0,false),44);
  assert.equal(pose(d.rows[0],4500,0,false),51);
  d.apply([a,b,c], 5000);
  d.apply([wait(a,9),b,c], 5100);
  assert.equal(pose(d.rows[0],5100,0,false),51);
  d.apply([wait(a,10),b,c], 5400);
  assert.equal(d.rows[0].since,5400);
});

test('every additional thread is reachable, including a newly waiting tenth', () => {
  const d = new Desks(), all = work(20);
  d.apply(all, 0);
  assert.deepEqual(d.page.map(x=>x.id),all.slice(0,9).map(x=>x.id));
  d.apply([wait(all[9],1),...all.slice(0,9),...all.slice(10)],100);
  assert.equal(d.focus, 109);
  assert.equal(d.start, 9);
  d.nextPage(1);
  assert.deepEqual(d.page.map(x=>x.id),[118,119]);
  d.step(1); d.step(1);
  assert.equal(d.focus,100);
  d.nextPage(-1);
  assert.equal(d.focus,118);
});

test('desks clear the tap target and gap minimums in every layout', () => {
  for (let n = 1; n <= 9; n++) {
    const rects = layout(n);
    for (const a of rects) {
      assert.ok(a.w >= 87 && a.h >= 60 && a.y >= 38 && a.y+a.h <= 307);
      assert.ok(a.x >= 11 && a.x+a.w <= 491);
      for (const b of rects) if (a !== b)
        assert.ok(Math.abs(a.x-b.x) >= a.w+11.99 || Math.abs(a.y-b.y) >= a.h+11.99);
    }
  }
});

test('unique finish frames, silent previews, reduced motion', () => {
  const demo = examples(9, 5500), d = new Desks();
  d.apply(demo, 6000);
  assert.equal(d.rows.filter(r => r.status === 'waiting').length, 2);
  assert.equal(d.rows.filter(r => r.status === 'done').length, 2);
  assert.ok(demo.every(r => r.id < 0));
  assert.ok(demo.every(r => r.title.length > r.shortName.length));
  assert.equal(new Set(demo.map(r => r.shortName)).size, 9);
  assert.deepEqual(['done','failed','stopped'].map(s=>pose(finish(d.rows[0],s),6300,0,true)),[66,64,65]);
  assert.equal(pose(d.rows[1],6100,1,true),51);
});

test('only a successful finish settles into tea, once per turn', () => {
  const d = new Desks(), [a,b] = work(2);
  d.apply([a,b], 0);
  d.apply([finish(a),b], 1000);
  const done = d.rows[0];
  assert.equal(deskPhase(done, 1000, false), 'celebrate');
  assert.equal(pose(done, 1000, 0, false), 52);
  assert.equal(deskPhase(done, 3199, false), 'celebrate');
  assert.equal(deskPhase(done, 3200, false), 'tea');
  assert.equal(pose(done, 3200, 0, false), 66);
  assert.equal(deskPhase(done, 1000, true), 'tea');
  // A late title or another desk's request cannot repeat the celebration.
  d.apply([wait(b,1), {...finish(a), shortName:'Sound'}], 3400);
  assert.deepEqual(d.rows.map(r => deskPhase(r, 3400, false)), ['tea','waiting']);
  assert.equal(d.focus, b.id);
  d.apply([a,b], 3500);
  assert.equal(deskPhase(d.rows[0], 3500, false), 'working');
  d.apply([finish(a,'failed'), finish(b,'stopped')], 4200);
  for (const reduced of [false, true])
    assert.deepEqual(d.rows.map(r => deskPhase(r, 9000, reduced)), ['failed','stopped']);
});

test('pixel clipping preserves numeric endings and resolves collisions independently of order', () => {
  const names = ['WWWWest', 'WWWWide', 'WWWWork 3', '中文😀😀😀', '中文😀😀文', 'Checkout'];
  const rows = work(names.length).map((r,i) => ({ ...r, shortName: names[i] }));
  const measure = text => [...text].reduce((width,c) => width + (/[W中文😀]/u.test(c) ? 22 : 11), 0);
  const labels = captions(rows, 88, measure);
  assert.equal(new Set(labels.values()).size, rows.length);
  assert.equal(labels.get(100), 'WWW…');
  assert.equal(labels.get(101), 'WW… 2');
  assert.equal(labels.get(102), 'WW… 3');
  assert.equal(labels.get(105), 'Checkout');
  for (const name of labels.values()) assert.ok(measure(name) <= 88);
  assert.deepEqual(captions(rows.reverse(), 88, measure), labels);
});

test('footer wraps words and clips only whole graphemes, including unspaced text', () => {
  const parts = new Intl.Segmenter();
  const measure = s => [...parts.segment(s)].length;
  assert.deepEqual(titleLines('Short',8,measure),['Short']);
  assert.deepEqual(titleLines('Desk layout review',11,measure),['Desk layout','review']);
  assert.deepEqual(titleLines('Review sign colours',9,measure),['Review','sign col…']);
  const emoji = '👩🏾‍💻', accent = 'e\u0301';
  assert.deepEqual(titleLines('中文' + emoji + '翻' + accent + '訳文', 3, measure),
    ['中文' + emoji, '翻' + accent + '…']);
  assert.deepEqual(titleLines('한국어결제화면', 4, measure), ['한국어결', '제화면']);
});

function testWindow() {
  const drawn = [], fills = [], frames = [], messages = [], w = Object.create(CrewWindow.prototype);
  const ctx = {
    canvas: {style: {}},
    save(){}, restore(){}, clearRect(){}, fillRect(){}, roundRect(){}, beginPath(){}, clip(){},
    translate(){}, scale(){}, rotate(){}, moveTo(){}, lineTo(){}, closePath(){}, stroke(){},
    ellipse(){}, arc(){}, bezierCurveTo(){}, quadraticCurveTo(){},
    createRadialGradient: () => ({ addColorStop(){} }), createLinearGradient: () => ({ addColorStop(){} }),
    fill(){ fills.push(this.fillStyle) },
    drawImage(art, x, y){ if (art === w.art) frames.push(x / 220 + y / 134 * 8) },
    fillText(s, x, y){ drawn.push({s, x, y, ink:this.fillStyle}) }, measureText: s => ({width: s.length * 12})
  };
  Object.assign(w, {live:new Desks(), visible:false, backlight:255, ctx, say:m=>messages.push(m),
    reduced:{matches:true}, stateAt:performance.now(), art:{naturalWidth:1760}});
  return {w, drawn, fills, frames, messages};
}

test('a request stays yellow while another desk quietly goes from a white label to tea', () => {
  assert.deepEqual([colors.working, colors.waiting, colors.done, restPlate],
    ['#ffffff', '#ffda38', '#a5c7b1', '#29332f']);
  const {w, drawn, fills, frames, messages} = testWindow();
  const rows = work(9).map((r, i) => ({ ...r, shortName:'Job ' + i }));
  rows[1] = wait(rows[1], 1);
  w.update({rows}, true);
  assert.ok(w.draw());
  const working = drawn.find(t => t.s === 'Job 0');
  assert.equal(working.ink, colors.working);
  assert.ok(fills.includes(colors.waiting));
  assert.ok(!fills.includes(restPlate));
  drawn.length = fills.length = frames.length = 0;
  rows[0] = finish(rows[0]);
  w.update({rows}, true);
  assert.ok(w.draw());
  assert.equal(frames[0], 66);
  assert.equal(frames[1], 51);
  assert.ok(fills.includes(restPlate));
  assert.ok(fills.includes(colors.waiting));
  const resting = drawn.find(t => t.s === 'Job 0');
  assert.equal(resting.y, working.y);
  assert.equal(resting.ink, colors.done);
  assert.equal(w.live.focus, rows[1].id);
  w.live.step(-1);
  assert.ok(w.draw());
  assert.ok(drawn.some(t => t.s.includes('Tea break')));
  assert.ok(messages.every(m => m.log && !m.line));
  assert.equal(messages.length, 2);
});

test('a solo tea break yields to the board, opens only its own row and leaves on the next turn', () => {
  const {w, messages, frames} = testWindow(), [a] = work(1);
  const result = {rows:[finish(a)]};
  const state = fields => w.state(JSON.stringify({t:'state', base:'idle', busy:0, mood:'calm', ...fields}));
  w.update(result, true);
  assert.equal(w.draw(), false);
  state({});
  assert.ok(w.draw());
  assert.deepEqual(frames, [66]);
  w.touch(250, 170);
  w.release();
  assert.deepEqual(messages.filter(m => m.line).map(m => JSON.parse(m.line)),
    [{t:'ev',kind:'drawer',did:'pick',data:{id:a.id}}]);

  for (const fields of [
    {card:{a:0,k:'r',t:'Tests passed',at:[0,1]}},
    {attn:{id:21,agent:'claude',kind:'question'}},
    {show:{i:1,h:'Results',a:0,g:'codex'}}, {pic:['h',0,'codex',0,1]},
    {list:[[a.id,'i',0,'codex',a.title,'Study']]}, {base:'asleep'}, {base:'working', busy:1},
  ]) {
    state(fields);
    assert.equal(w.draw(), false, JSON.stringify(fields));
  }
  state({});
  w.event('{"t":"ev","kind":"talk_on"}');
  assert.equal(w.draw(), false);
  w.event('{"t":"ev","kind":"talk_off"}');
  assert.ok(w.draw());
  w.update(result, false);
  assert.equal(w.draw(), false);
  w.update(result, true);
  assert.ok(w.draw());
  w.update({rows:[a]}, true);
  assert.equal(w.draw(), false);
  assert.equal(messages.filter(m => m.line).length, 1);
});

test('solo preview shows the sign then tea, never opens a real thread and yields to a request', () => {
  const {w, messages, drawn, frames} = testWindow();
  w.reduced.matches = false;
  w.update({rows:work(1)}, true);
  w.preview(1);
  assert.ok(w.draw());
  assert.equal(w.desks.rows[0].status, 'working');
  w.demo.start -= 3700;
  assert.ok(w.draw());
  assert.ok(drawn.some(t => t.s === '✓ DONE'));
  w.desks.rows[0].since -= 2300;
  assert.ok(w.draw());
  assert.equal(frames.at(-1), 66);
  assert.ok(messages.at(-1).log.includes('tea=1'));
  w.touch(250, 370);
  w.release();
  assert.ok(messages.every(m => !m.line));
  w.update({rows:[wait(work(1)[0], 2)], waiting:1}, true);
  assert.equal(w.demo, null);
  assert.equal(w.draw(), false);
});

test('renaming a waiting desk refreshes the caption, not its knock, open target or status', () => {
  const {w, drawn, messages} = testWindow();
  const [a,b] = work(2), pending = wait({...b, title:'Store shipping charges', shortName:'Shipping'}, 1);
  w.update({rows:[a,pending]},true);
  const since = w.live.rows[1].since;
  assert.ok(w.draw());
  assert.ok(drawn.some(t=>t.s==='Shipping'));
  drawn.length = 0;
  w.update({rows:[{...pending, shortName:'Freight'},a]},true);
  assert.ok(w.draw());
  assert.equal(w.live.rows[1].since, since);
  assert.equal(w.live.focus, b.id);
  assert.ok(drawn.some(t=>t.s==='Store shipping charges'));
  assert.ok(drawn.some(t=>t.s.includes('Question') && t.ink===colors.waiting));
  assert.ok(!drawn.some(t=>t.s==='Shipping'));
  const caption = drawn.find(t=>t.s==='Freight');
  assert.equal(w.hit(caption.x, caption.y), b.id);
  assert.equal(w.hit(251,344), 'open/101');
  assert.equal(messages.length,1);
  assert.doesNotMatch(messages[0].log,/Shipping|Freight|Store/);
});

test('seat taps only select, label picks the exact live row and stale taps do nothing', () => {
  const log = [], w = Object.create(CrewWindow.prototype);
  const d = new Desks(), [a, b] = work(2);
  Object.assign(w,{live:d,visible:true,say:m=>log.push(JSON.parse(m.line))});
  d.apply([a,b], 0);
  const click = (x,y) => {w.touch(x,y);w.release()};
  click(380,120);
  assert.equal(d.focus,b.id);
  assert.equal(log.length,0);
  click(248,365);
  assert.deepEqual(log,[{t:'ev',kind:'drawer',did:'pick',data:{id:101}}]);
  w.touch(248,365);
  d.apply([a],100);
  w.release();
  assert.equal(log.length,1);
  w.demo = {desks:new Desks()};
  w.demo.desks.apply(examples(5,0),0);
  click(100,100); click(250,370);
  assert.equal(log.length,1);
  click(225,27);
  assert.equal(w.demo,null);
});

function tap(w, x, y) {
  w.touch(x, y);
  w.release();
}

test('one tap selects, two zoom either way, and the focused title opens the exact thread', () => {
  const {w, frames, drawn, fills, messages} = testWindow(), [a, b] = work(2);
  a.shortName = 'Front end';
  b.shortName = 'Back end';
  w.update({rows:[a, b]}, true);
  assert.ok(w.draw());
  assert.equal(drawn.find(t => t.s === 'Focus').ink, '#eff6fd');
  assert.equal(fills.at(-1), '#22282d');
  tap(w, 380, 120);
  assert.equal(w.live.focus, b.id);
  assert.equal(w.live.pinned, null);
  tap(w, 381, 121);
  frames.length = drawn.length = 0;
  assert.ok(w.draw());
  assert.equal(frames.length, 1);
  assert.ok(drawn.some(t => t.s === b.shortName));
  assert.equal(w.live.pinned, b.id);
  tap(w, 55, 352);
  assert.equal(w.live.pinned, a.id);
  assert.equal(w.live.focus, a.id);
  tap(w, 447, 352);
  assert.equal(w.live.pinned, b.id);
  tap(w, 250, 344);
  tap(w, 250, 160);
  tap(w, 250, 160);
  frames.length = drawn.length = 0;
  assert.ok(w.draw());
  assert.equal(frames.length, 2);
  assert.ok(drawn.some(t => t.s === a.shortName));
  assert.ok(drawn.some(t => t.s === b.shortName));
  assert.equal(w.live.pinned, null);
  assert.equal(w.live.focus, b.id);
  assert.deepEqual(messages.filter(m => m.line).map(m => JSON.parse(m.line)),
    [{t:'ev',kind:'drawer',did:'pick',data:{id:b.id}}]);
});

test('Mac click counts respect system timing and rapid pairs without zooming a different desk', () => {
  const {w, messages} = testWindow(), rows = work(2);
  w.update({rows}, true);
  assert.ok(w.draw());
  const click = (x, count) => { w.touch(x, 160); w.release(count); };
  click(120, 1);
  click(380, 2);
  assert.equal(w.live.pinned, null);
  click(380, 1);
  click(380, 1);
  assert.equal(w.live.pinned, null);
  click(380, 2);
  assert.equal(w.live.pinned, rows[1].id);
  click(380, 3);
  click(380, 4);
  assert.equal(w.live.pinned, null);
  assert.ok(messages.every(m => !m.line));
});

test('Focus stays pinned through requests and the yellow count reaches a waiting tenth desk', () => {
  const {w, drawn, messages} = testWindow(), rows = work(10);
  w.update({rows}, true);
  assert.ok(w.draw());
  tap(w, 310, 386);
  const [a] = rows;
  rows[9] = wait(rows[9], 3);
  w.update({rows, waiting:1}, true);
  w.state(JSON.stringify({t:'state',base:'working',attn:{id:rows[9].id}}));
  assert.ok(w.draw());
  assert.equal(w.live.focus, a.id);
  assert.equal(w.live.pinned, a.id);
  const since = w.live.rows[9].since;
  rows[0] = wait(a, 4);
  w.update({rows, waiting:2}, true);
  drawn.length = 0;
  assert.ok(w.draw());
  assert.ok(drawn.some(t => t.s.includes('1 other needs you') && t.ink === colors.waiting));
  tap(w, 320, 24);
  assert.equal(w.live.pinned, null);
  assert.equal(w.live.focus, rows[9].id);
  assert.equal(w.live.start, 9);
  assert.equal(w.live.rows[9].since, since);
  assert.ok(messages.every(m => !m.line));
});

test('a pinned finish shows tea, then releases its seat without opening a replacement', () => {
  const {w, frames, messages} = testWindow(), [a, b, c] = work(3);
  w.update({rows:[a,b,c]}, true);
  assert.ok(w.draw());
  tap(w, 310, 386);
  w.update({rows:[wait(c, 1), finish(a), b], waiting:1}, true);
  frames.length = 0;
  assert.ok(w.draw());
  assert.equal(w.live.pinned, a.id);
  assert.deepEqual(frames, [66]);
  w.touch(250, 344);
  w.update({rows:[wait(c, 1), b], waiting:1}, true);
  w.release();
  assert.equal(w.live.pinned, null);
  assert.equal(w.live.focus, c.id);
  assert.ok(messages.every(m => !m.line));
});

test('a late tap, a different desk or a drag breaks the double tap', t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const {w, messages} = testWindow();
  w.update({rows:work(2)}, true);
  assert.ok(w.draw());
  tap(w, 120, 120);
  now += 1500;
  tap(w, 120, 120);
  assert.equal(w.live.pinned, null);
  tap(w, 380, 120);
  assert.equal(w.live.pinned, null);
  w.touch(380, 120);
  w.touch(380, 200);
  w.release();
  tap(w, 380, 120);
  assert.equal(w.live.pinned, null);
  assert.ok(messages.every(m => !m.line));
});

test('preview zoom is local and neither disabling Fleet nor returning to one worker leaves a pin', () => {
  const {w, messages} = testWindow(), rows = work(2);
  w.update({rows}, true);
  w.preview(5);
  assert.ok(w.draw());
  tap(w, 100, 100);
  tap(w, 100, 100);
  assert.equal(w.desks.pinned, w.desks.rows[0].id);
  tap(w, 250, 344);
  assert.equal(w.live.pinned, null);
  w.preview(0);
  assert.ok(w.draw());
  tap(w, 310, 386);
  tap(w, 140, 24);
  assert.equal(w.live.pinned, null);
  for (const [next, enabled] of [[rows, false], [rows.slice(0, 1), true]]) {
    w.update({rows}, true);
    assert.ok(w.draw());
    tap(w, 310, 386);
    assert.equal(w.live.pinned, rows[0].id);
    w.update({rows:next}, enabled);
    assert.equal(w.draw(), false);
    assert.equal(w.live.pinned, null);
  }
  assert.ok(messages.every(m => !m.line));
});
