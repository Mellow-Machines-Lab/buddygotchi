import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { DesktopKeys } from '../web/crew-keys.js';
import { FocusRig } from '../web/crew-focus.js';
import { ModeIndicator } from '../web/crew-row.js';
import { AutoView } from '../web/crew-auto.js';
import { workPace, touches } from '../web/crew-motion.js';
import { CrewWindow, Desks, captions, colors, deskPhase, examples, layout, restPlate, titleLines, waitingLabel } from '../web/crew.js';
import { acts, breaks, cell, chats, climbAt, frameAt, holds, openings, pose, reminders, rests, stills, tiers, wins, workStrips } from '../web/crew-motion.js';

const work = n => Array.from({ length: n }, (_, i) =>
  ({ id: 100 + i, title: 'Research', client: 'codex', status: 'working', act: 'working', kind: '', request: 0 }));
const wait = (row, request, kind = 'question') => ({ ...row, status: 'waiting', request, kind });
const finish = (row, status = 'done') => ({ ...row, status, request: 0 });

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

test('the Mac enables keys only for live desks, including solo and pinned work', () => {
  const w = Object.assign(Object.create(CrewWindow.prototype), {
    live: new Desks(), backlight: 255, moments: new Map(), reduced: {matches:false}
  });
  const rows = work(12);
  const state = changes => w.state(JSON.stringify({t:'state',base:'working',busy:1,vol:3,...changes}));
  const update = (list, allowed = true, enabled = true) =>
    w.update({rows:list,watched:100,workSoundsAllowed:allowed},enabled,0);
  const heard = () => w.soundingDesks(performance.now()).map(row => row.id);
  state(); update(rows.slice(0,1));
  assert.deepEqual(heard(), [100]);
  update(rows);
  assert.equal(heard().length, 9);
  w.live.nextPage(1);
  assert.deepEqual(heard(), [109,110,111]);
  w.live.pinned = w.live.focus;
  assert.deepEqual(heard(), [109]);
  update(rows, true, false);
  assert.deepEqual(heard(), [100]);
  update(rows, false);
  assert.deepEqual(heard(), []);
  update(rows);
  for (const change of [{vol:0},{base:'asleep'},{busy:0},{list:[]},{when:['oncall']},
                         {attn:{id:4}},{card:{}},{show:{}}]) {
    state(change);
    assert.deepEqual(heard(), []);
  }
  state({pic:{},wact:{kind:'read'}});
  assert.deepEqual(heard(), [109,110,111], 'live work pictures keep the current page audible');
  w.preview(5); assert.deepEqual(heard(), []); w.preview(0);
  w.faceDown = true; assert.deepEqual(heard(), []); w.faceDown = false;
  w.event('{"kind":"talk_on"}'); assert.deepEqual(heard(), []); w.event('{"kind":"talk_off"}');
  w.state('{"t":"do","id":4,"name":"react"}'); assert.deepEqual(heard(), []);
  w.event('{"kind":"ended","data":{"id":4}}'); assert.deepEqual(heard(), [109,110,111]);
  assert.deepEqual(w.soundingDesks(w.stateAt + 22000), []);
  update([rows[0], wait(rows[1],5)]);
  assert.deepEqual(heard(), []);
  w.reset(); assert.deepEqual(heard(), []);
});

test('Soft Mechanical matches the reviewed 27 strikes through the desk mixer', () => {
  const {render}=createRequire(import.meta.url)('../../characters/boop/design/slime-blob/sound/sfx.js');
  const keys=new DesktopKeys(render), hash=createHash('sha256');
  const audio={createBuffer(_,n){const data=new Float32Array(n);return {getChannelData:()=>data}}};
  const rows=work(9), crew={soundingDesks:()=>rows,live:{workTime:t=>t,pace:1},workVolume:10};
  // Feed the same contacts in voice/variant order, independent of the
  // burst scheduler. The approved PCM is mono, 16-bit, 22050 Hz.
  for(let voice=0;voice<9;voice++)for(let variant=0;variant<3;variant++){
    keys.contact=()=>({id:rows[voice].id,voice,variant,gain:1});
    const data=keys.buffer(crew,0,audio,1764,22050).getChannelData(0);
    const pcm=Buffer.alloc(data.length*2);
    data.forEach((v,i)=>pcm.writeInt16LE(Math.round(v*32767),2*i));
    hash.update(pcm);
  }
  assert.equal(hash.digest('hex'),'c02c9a1f946fcc6c88137d2ff59ae6611d72eb6602839e895120c3520b3e42f6');
  for(const sampleRate of [8000,11025,22050,44100,48000]){
    const data=render('keyboard',{sampleRate,gain:.8}).data;
    assert.equal(data.length,Math.ceil(.08*sampleRate));
    assert.ok(data.every(v=>Number.isFinite(v)&&Math.abs(v)<.8));
    assert.equal(data[0],0);
    assert.ok(data.some(v=>v!==0));
    assert.ok(render('keyboard',{sampleRate,gain:0}).data.every(v=>v===0));
  }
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

test('waiting desks keep their own Mac start times through backfill, rename and handoff', () => {
  const d = new Desks(), [a,b,c] = work(3);
  const wall = 1_790_000_000_000;
  const first = {...wait(c,8), requestedAt:wall - 61100};
  const second = {...wait(a,9,'plan'), requestedAt:wall - 4900};
  d.apply([a,b,c], 0, wall);
  d.apply([first,second,b], 1000, wall);
  assert.deepEqual(d.rows.map(r=>r.id), [100,101,102]);
  assert.equal(d.focus,c.id);
  assert.equal(waitingLabel(d.rows[2], 1000), 'Question · 1m');
  assert.equal(waitingLabel(d.rows[0], 1099), 'Review plan');
  assert.equal(waitingLabel(d.rows[0], 1100), 'Review plan · 5s');
  // A duplicate after a wall-clock jump leaves the page clock intact.
  d.apply([{...second, shortName:'Plan'},b,c], 2100, wall + 66000);
  assert.equal(d.focus, a.id);
  assert.equal(d.rows[0].since, -3900);
  assert.equal(waitingLabel(d.rows[0], 2100), 'Review plan · 6s');
  d.apply([a,b,c], 5000, wall + 4000);
  d.apply([second,b,c], 5100, wall + 4100);
  assert.equal(d.rows[0].since, -3900);
  d.apply([{...second, request:10},b,c], 5400, wall + 4400);
  assert.equal(d.rows[0].since, -3900);
  d.apply([{...second, request:11, requestedAt:wall + 5000},b,c], 5500, wall + 4500);
  assert.equal(d.rows[0].since, 5500); // a future timestamp cannot delay the request
});

test('only the head gets a typed opening, follow-up and one reminder at 20 seconds', () => {
  const [a,b,c] = work(3);
  const rows = [wait(a,1), wait(b,2,'approve'), wait(c,3,'plan')].map(row => ({...row, since:0}));
  assert.deepEqual(rows.map(r => waitingLabel(r, 59999)), ['Question · 59s', 'Needs approval · 59s', 'Review plan · 59s']);
  assert.equal(new Set(rows.map(r => pose(r, 1000, false))).size, 3);
  for (const time of [900, 3600, 21000])
    assert.equal(new Set(rows.map(r => pose(r, time, false, {head:true}))).size, 3);
  for (const row of rows) {
    const head = time => pose(row, time, false, {head:true});
    const hold = holds[row.kind], opening = openings[row.kind], reminder = reminders[row.kind];
    assert.equal(head(900), frameAt(opening, 900));
    assert.equal(head(1200), frameAt(opening, 1200));
    assert.equal(head(3600), frameAt(opening, 3600));
    assert.equal(head(19999), opening.first + opening.count - 1);
    assert.equal(head(20000), reminder.first);
    assert.equal(head(65000), reminder.first + reminder.count - 1);
    assert.equal(pose(row, climbAt, false), hold.first + hold.count - 1);
    assert.equal(pose(row, climbAt, true, {head:true}), frameAt(hold, 1000));
  }
  assert.equal(pose({...rows[0],kind:''}, 900, false, {head:true}), frameAt(openings.approve, 900));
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
  const still = ['done','failed','stopped'].map(s => pose(finish(d.rows[0],s),6300,true));
  assert.deepEqual(still, [stills.tea.first, stills.failed.first, stills.stopped.first]);
  assert.equal(new Set(still).size, 3);
  assert.equal(pose(d.rows[1],6100,true),frameAt(holds.approve,1000));
});

test('only a successful finish settles into tea, once per turn', () => {
  const d = new Desks(), [a,b] = work(2);
  d.apply([a,b], 0);
  d.apply([finish(a),b], 1000);
  const done = d.rows[0];
  assert.equal(deskPhase(done, 1000, false), 'celebrate');
  assert.equal(pose(done, 1000, false), wins[0].first);
  assert.equal(deskPhase(done, 3199, false), 'celebrate');
  assert.equal(deskPhase(done, 3200, false), 'break');
  assert.equal(pose(done, 3200, false), stills.tea.first);
  assert.equal(deskPhase(done, 1000, true), 'break');
  // A late title or another desk's request cannot repeat the celebration.
  d.apply([wait(b,1), {...finish(a), shortName:'Sound'}], 3400);
  assert.deepEqual(d.rows.map(r => deskPhase(r, 3400, false)), ['break','waiting']);
  assert.equal(d.focus, b.id);
  d.apply([a,b], 3500);
  assert.equal(deskPhase(d.rows[0], 3500, false), 'working');
  d.apply([finish(a,'failed'), finish(b,'stopped')], 4200);
  for (const reduced of [false, true])
    assert.deepEqual(d.rows.map(r => deskPhase(r, 9000, reduced)), ['failed','stopped']);
});

test('four celebrations and five quiet breaks advance by successful turn, never by snapshot', () => {
  const d = new Desks(), [a,b,c] = work(3);
  const wall = 1_790_000_000_000;
  assert.deepEqual(rests, ['tea', 'stretch', 'look-around', 'melt', 'idle-proud']);
  assert.equal(wins.length, 4);
  for (let i = 0; i < 6; i++) {
    const now = i * 12000, completed = {...finish(a), finishedAt:wall + now};
    d.apply([completed, finish(b,'failed'), finish(c,'stopped')], now, wall + now);
    const row = d.rows[0], duration = i === 3 ? 3000 : 2200;
    assert.equal(row.win, i % 4);
    assert.equal(row.rest, rests[i % 5]);
    assert.equal(pose(row, now, false), wins[i % 4].first);
    assert.equal(deskPhase(row, now + duration - 1, false), 'celebrate');
    assert.equal(deskPhase(row, now + duration, false), 'break');
    const strip = row.rest === 'tea' ? stills.tea : breaks[row.rest];
    assert.equal(pose(row, now + duration, false), strip.first);
    assert.equal(pose(row, now + 11999, false), strip.first + strip.count - 1);
    assert.equal(pose(row, now, true), stills.tea.first);
    d.apply([b, c, {...completed, shortName:'Results'}], now + 5000, wall + now + 5000);
    assert.equal(d.rows[0].turn, i);
    assert.equal(d.rows[0].since, now);
  }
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

test('work loops through three takes, keeps desks out of phase and respects chat and tier poses', () => {
  const [a,b] = work(2);
  for (const act of acts) {
    const row = {...a, act}, strip = workStrips[act];
    const samples = Array.from({length:111}, (_, i) => pose(row, 1000, false, {clock:i*100}));
    assert.equal(new Set(samples).size, 111);
    assert.equal(Math.min(...samples), strip.first);
    assert.equal(Math.max(...samples), strip.first + strip.count - 1);
    assert.equal(pose(row, 11100, false), samples[0]);
    assert.notEqual(pose({...b, act}, 0, false), samples[0]);
    assert.equal(pose(row, 0, true), pose(row, 60000, true));
  }
  for (const tier of tiers) {
    assert.equal(pose({...a, act:'tool_use'}, 0, true, {tier}), frameAt(workStrips[tier],1200));
    for (const act of [...acts.slice(1), ...chats])
      assert.equal(pose({...a, act}, 0, true, {tier}), frameAt(workStrips[act],1200));
  }
});

test('pixel clipping preserves numeric endings and resolves collisions independently of order', () => {
  const names = ['WWWWest', 'WWWWide', 'WWWWork 3', '中文😀😀😀', '中文😀😀文', 'Checkout'];
  const rows = work(names.length).map((r,i) => ({ ...r, title: names[i] }));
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
  const title = '云仓成本配送方案对比';
  const balanced = titleLines(title, 9, measure);
  assert.equal(balanced.join(''), title);
  assert.ok(balanced.every(line => measure(line) >= 3 && measure(line) <= 7));
});

function displayRig() {
  const rig = new FocusRig(null, assert.fail);
  rig.board = {
    power(on) { this.on=on; this.frame = on ? {width:502,height:410} : null; },
    send(){}, drawNow(){}, touch(){}, release(){}
  };
  return rig;
}

function testWindow() {
  const drawn = [], fills = [], frames = [], messages = [], views = [], w = Object.create(CrewWindow.prototype);
  const ctx = {
    canvas: {style: {}},
    save(){}, restore(){}, clearRect(){}, fillRect(){}, roundRect(){}, rect(){}, beginPath(){}, clip(){},
    translate(){}, scale(){}, rotate(){}, quadraticCurveTo(){}, moveTo(){}, lineTo(){}, closePath(){}, stroke(){},
    ellipse(){}, arc(){}, bezierCurveTo(){}, quadraticCurveTo(){},
    createRadialGradient: () => ({ addColorStop(){} }), createLinearGradient: () => ({ addColorStop(){} }),
    fill(){ fills.push(this.fillStyle) },
    drawImage(art, x, y, width, height) {
      if (art === w.stage) return frames.push('live');
      assert.ok(art === w.art || art === w.workArt);
      assert.equal(width, cell.width);
      assert.equal(height, cell.height);
      frames.push(x / width + y / height * cell.columns);
    },
    fillText(s, x, y){ drawn.push({s, x, y, ink:this.fillStyle}) }, measureText: s => ({width: s.length * 12})
  };
  Object.assign(w, {live:new Desks(), visible:false, backlight:255, ctx, say:m=>('canFocus' in m ? views : messages).push(m),
    reduced:{matches:true}, stateAt:performance.now(), moments:new Map(),
    art:{naturalWidth:cell.columns * cell.width}, workArt:{naturalWidth:cell.columns * cell.width},
    focusRig:displayRig(), stage:{}, surface:{putImageData(){}}});
  const state = fields => w.state(JSON.stringify({t:'state', base:'working', mood:'calm', ...fields}));
  const paint = () => {
    frames.length = drawn.length = fills.length = 0;
    assert.ok(w.draw({width:502, height:410}));
    return frames;
  };
  return {w, drawn, fills, frames, messages, views, state, paint};
}

test('a delayed Mac snapshot preserves age, suppresses stale wins and ignores repeated events', t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const {w, paint, drawn, messages} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  const mac = 1_790_000_000_000;
  const rows = [{...wait(a,1,'approve'), requestedAt:mac - 9700}, {...finish(b), finishedAt:mac - 3200}];
  w.update({rows, waiting:1}, true, mac);
  assert.equal(paint()[1], stills.tea.first);
  assert.ok(drawn.some(t => t.s.includes('Needs approval · 9s')));
  assert.ok(!drawn.some(t => t.s.includes('✓ DONE')));
  now += 500;
  w.update({rows, waiting:1}, true, mac + 500);
  paint();
  assert.ok(drawn.some(t => t.s.includes('Needs approval · 10s')));
  assert.equal(w.live.rows[1].turn, 0);
  assert.equal(messages.length, 1);
  assert.ok(!messages[0].line);
});

test('the firmware frame follows the exact watched act or Moment owner, even for identical titles', () => {
  const {w, state, paint, messages} = testWindow(), [a,b,c] = work(3);
  w.reduced.matches = false;
  const rows = [{...a, act:'terminal'}, finish(b), finish(c)];
  const update = owners => w.update({rows, watched:a.id, owners}, true);
  const end = id => w.event(JSON.stringify({t:'ev', kind:'ended', data:{id, how:'cut'}}));
  update({});
  state({act:'analyzing'});
  assert.equal(w.liveDesk(), undefined);
  state({act:'terminal'});
  assert.equal(w.liveDesk().id, a.id);
  state({card:{t:'Results'}});
  assert.equal(w.liveDesk(), undefined);
  state({act:'terminal'});
  const args = {who:{thread:'Research', agent:'codex'}, outcome:'success'};
  for (const id of [7,8]) w.state(JSON.stringify({t:'do', id, name:'task_complete', args}));
  assert.equal(w.liveDesk(), undefined);
  update({7:a.id, 8:b.id}); // wrong status, no fallback to the queued Moment
  assert.equal(w.liveDesk(), undefined);
  update({7:c.id, 8:b.id});
  assert.deepEqual(paint().map(x => x === 'live'), [false, false, true]);
  end(999);
  assert.equal(w.liveDesk().id, c.id);
  end(7);
  assert.equal(w.liveDesk().id, b.id);
  update({8:999}); // stale owner
  assert.equal(w.liveDesk(), undefined);
  end(8);
  w.state(JSON.stringify({t:'do', id:9, name:'task_complete', args:{outcome:'success'}}));
  assert.equal(w.liveDesk(), undefined);
  w.reset();
  assert.equal(w.draw(), false);
  state({act:'terminal'});
  assert.equal(w.liveDesk().id, a.id);
  assert.ok(messages.every(m => !m.line));
});

test('thanks follow the worker and spoken wins follow the finished desk without a wire name', () => {
  const {w, state, paint, messages} = testWindow(), [a,b,c] = work(3);
  w.reduced.matches = false;
  const update = owners => w.update({rows:[a,b,finish(c)], watched:a.id, owners}, true);
  state({});
  update({});
  w.state('{"t":"do","id":4,"name":"react","args":{"clip":"ack-bow"}}');
  assert.ok(!paint().includes('live')); // Wait for the owner, never thank the watched worker by default.
  update({4:c.id});
  assert.ok(!paint().includes('live'));
  update({4:b.id});
  assert.equal(paint()[1], 'live');
  w.state('{"t":"do","id":5,"name":"task_complete","args":{"outcome":"success","say":{}}}');
  update({4:b.id,5:c.id});
  assert.equal(paint()[1], 'live');
  w.event('{"t":"ev","kind":"ended","data":{"id":4}}');
  assert.equal(paint()[2], 'live');
  update({5:b.id});
  assert.ok(!paint().includes('live'));
  assert.ok(messages.every(m => !m.line));
});

test('every answer gesture follows its own worker and yields to the next request', () => {
  for (const clip of ['ack-bounce', 'ack-glow', 'ack-bow', 'ack-nod']) {
    const {w, state, paint} = testWindow(), [a,b] = work(2);
    w.reduced.matches = false;
    state({});
    w.update({rows:[a,b], watched:a.id, owners:{7:b.id}}, true);
    w.state(JSON.stringify({t:'do', id:7, name:'react', args:{clip}}));
    assert.equal(paint()[1], 'live', clip);
    w.update({rows:[wait(a,2),b], watched:a.id, owners:{7:b.id}}, true);
    state({attn:{id:2,kind:'question'}});
    assert.equal(paint()[0], 'live');
    assert.notEqual(paint()[1], 'live');
  }
});

test('a chat ending stays on its finished desk and never borrows another worker', () => {
  const {w, state, paint} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  state({});
  const update = (row, owners) => w.update({rows:[a,row], watched:a.id, owners}, true);
  for (const reply of ['nod', 'nod-full', 'nod-relieved', 'tilt', 'wince']) {
    const ended = finish(b, reply === 'wince' ? 'failed' : 'done');
    update(ended, {});
    w.state(JSON.stringify({t:'do',id:8,name:'react',args:{reply,mood:'calm',say:{}}}));
    assert.ok(!paint().includes('live'), reply);
    update(ended, {8:b.id});
    assert.deepEqual(paint().map(x => x === 'live'), [false, true], reply);
    update(b, {8:b.id}); // new work in the same thread
    assert.ok(!paint().includes('live'), reply);
    w.event('{"t":"ev","kind":"ended","data":{"id":8}}');
  }
});

test('a greeting uses the watched worker and cannot leak onto the selected or a waiting desk', () => {
  const {w, state, paint} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  w.update({rows:[a,b], watched:b.id}, true);
  state({act:'analyzing'});
  w.state('{"t":"do","id":1,"name":"react","args":{"clip":"greet-sway"}}');
  assert.equal(w.live.focus, a.id);
  assert.equal(paint()[1], 'live');
  w.update({rows:[a,b]}, true);
  assert.ok(!paint().includes('live'));
  w.update({rows:[a,wait(b,12)], watched:a.id}, true);
  assert.ok(!paint().includes('live'));
  state({attn:{id:12}});
  assert.equal(paint()[1], 'live');
});

test('a manual reaction yields to the board for its own command only and restores both pins', () => {
  const {w, state, paint, messages} = testWindow(), rows = work(2);
  w.reduced.matches = false;
  const update = previewID => w.update({rows, watched:rows[0].id, previewID}, true);
  const end = (id, how) => w.event(JSON.stringify({t:'ev',kind:'ended',data:{id,how}}));
  state({});
  update(2);
  paint();
  w.toggleZoom();
  w.state('{"t":"do","id":1,"name":"react","args":{}}');
  w.state('{"t":"do","id":2,"name":"react","args":{"clip":"greet-spin"}}');
  paint();
  end(1, 'done');
  assert.equal(w.draw(), false);
  assert.equal(w.visible, false);
  end(2, 'cut');
  paint();
  assert.equal(w.live.pinned, rows[0].id);
  w.preview(5);
  paint();
  w.toggleZoom();
  const demo = w.demo, pin = demo.desks.pinned;
  w.state('{"t":"do","id":3,"name":"react","args":{"clip":"ack-nod"}}');
  paint();
  update(3);
  assert.equal(w.draw(), false);
  end(3, 'skipped');
  paint();
  assert.equal(w.demo, demo);
  assert.equal(w.demo.desks.pinned, pin);
  assert.ok(messages.every(m => !m.line));
});

test('a real request or quiet motion prevents a manual win from taking over Fleet', () => {
  const {w, state, paint} = testWindow(), [a,b] = work(2);
  w.update({rows:[a,b], previewID:8}, true);
  w.state('{"t":"do","id":8,"name":"task_complete","args":{"outcome":"success"}}');
  state({});
  paint(); // Reduced motion.
  w.reduced.matches = false;
  state({when:['oncall']});
  paint();
  state({});
  assert.equal(w.draw(), false);
  w.update({rows:[a,wait(b,17)], previewID:8}, true);
  paint(); // The incoming roster alone is enough.
  state({attn:{id:17}});
  assert.equal(paint()[1], 'live');
  w.update({rows:[a,b], previewID:8}, true);
  w.preview(5);
  assert.equal(w.demo, null);
  paint(); // The wire still shows a live request.
  w.reset();
  state({});
  paint();
});

test('a shared call cannot put another session’s words on the watched desk', t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const {w, state, paint} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  w.update({rows:[a,b], watched:a.id}, true);
  state({});
  assert.equal(paint()[0], 'live');
  w.state('{"t":"do","name":"call","id":6,"args":{"slot":2}}');
  assert.ok(!paint().includes('live'));
  w.event('{"t":"ev","kind":"ended","data":{"id":6}}');
  now += 2499;
  assert.ok(!paint().includes('live'));
  now++;
  assert.equal(paint()[0], 'live');
  state({wact:['check','Tests']});
  assert.ok(!paint().includes('live'));
  w.update({rows:[a,wait(b,7)], watched:a.id}, true);
  state({attn:{id:7}});
  assert.equal(paint()[1], 'live');
});

test('the Fleet header counts each recent result once even with only one active category', () => {
  const {w, state, paint, drawn} = testWindow(), [a,b,c,d] = work(4);
  state({});
  for (const row of [a, wait(a,1)]) {
    w.update({rows:[row, finish(b), finish(c,'failed'), finish(d,'stopped')]}, true);
    paint();
    assert.deepEqual(drawn.filter(x => x.y === 24).map(x => x.s), [row === a ? '1 working' : '1 needs you', '3 ended']);
  }
});

test('a named finish face stays off a restarted worker and anonymous replies have no desk', () => {
  const {w, state, paint, messages} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  state({});
  const update = owner => w.update({rows:[a,owner], watched:a.id, owners:{10:b.id}}, true);
  update(finish(b));
  const args = {who:{agent:b.client, thread:b.title}};
  w.state(JSON.stringify({t:'do', id:10, name:'react', args}));
  assert.equal(w.liveDesk()?.id, b.id);
  assert.equal(paint()[1], 'live');
  update(b);
  assert.equal(w.liveDesk(), undefined);
  assert.ok(!paint().includes('live'));
  w.event('{"t":"ev","kind":"ended","data":{"id":10}}');
  w.state('{"t":"do","id":11,"name":"reply_ready","args":{}}');
  assert.equal(w.liveDesk(), undefined);
  assert.ok(!paint().includes('live'));
  w.event('{"t":"ev","kind":"ended","data":{"id":11}}');
  assert.equal(w.liveDesk()?.id, a.id);
  assert.ok(messages.every(m => !m.line));
});

test('Fleet cycles waiting seats across pages without moving the live knock or replaying any alert', () => {
  const {w, state, paint, drawn, messages} = testWindow(), rows = work(11);
  w.reduced.matches = false;
  w.update({rows}, true);
  rows[0] = wait(rows[0], 7);
  rows[2] = wait(rows[2], 8, 'plan');
  rows[9] = wait(rows[9], 9, 'approve');
  w.update({rows, waiting:3}, true);
  const clickCount = () => {
    const count = drawn.find(t => t.s === '3 need you');
    assert.equal(count.ink, colors.waiting);
    tap(w, count.x, count.y);
  };
  state({attn:{id:rows[9].id}}); // a row ID cannot serve as a request ID
  assert.ok(!paint().includes('live'));
  state({attn:{id:9}});
  assert.equal(w.liveDesk().id, rows[9].id);
  const since = w.live.rows[9].since;
  for (const seat of [0, 2, 9, 0]) {
    assert.equal(w.live.focus, rows[seat].id);
    assert.equal(paint().filter(x => x === 'live').length, seat === 9 ? 1 : 0);
    if (seat === 9) assert.equal(w.live.start, 9);
    clickCount();
  }
  assert.equal(w.live.rows[9].since, since);
  assert.equal(messages.length, 1);
  assert.ok(!messages[0].line);
});

test('a real request takes over from preview, while a call or reduced motion holds the pose still', () => {
  const {w, paint, state, messages} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  w.update({rows:[a,b], watched:a.id}, true);
  state({});
  w.preview(5);
  assert.ok(!paint().includes('live'));
  state({attn:{id:17}});
  assert.equal(w.demo, null);
  assert.ok(!paint().includes('live')); // waiting for a matching roster
  w.update({rows:[a,wait(b,17,'plan')], waiting:1}, true);
  assert.equal(paint()[1], 'live');
  state({attn:{id:17}, when:['oncall']});
  const still = [...paint()];
  assert.equal(still[1], frameAt(holds.plan,1000));
  state({attn:{id:17}});
  w.reduced.matches = true;
  assert.deepEqual(paint(), still);
  assert.ok(messages.every(m => !m.line));
});

test('each new head keeps its live gesture while the elapsed label counts from the Mac request', t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const {w, paint, state, drawn, messages} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  const mac = 100000, pending = {...wait(b,2,'approve'), requestedAt:mac - 62000};
  const ask = id => state({attn:{id}});
  w.update({rows:[wait(a,1),pending], waiting:2}, true, mac);
  ask(1);
  assert.equal(paint()[0], 'live');
  now += 900;
  ask(1);
  assert.equal(w.headSince, 1000);
  w.update({rows:[pending,a], waiting:1}, true, mac + 900);
  assert.ok(!paint().includes('live')); // stale board ID after the first resolution
  ask(2);
  assert.equal(w.headSince, now);
  assert.equal(paint()[1], 'live');
  assert.ok(drawn.some(t => t.s.includes('Needs approval · 1m')));
  now += 3600;
  assert.equal(paint()[1], 'live');
  state({attn:{id:2, agent:'claude', project:'Checkout'}});
  assert.equal(w.headSince, now - 3600); // late project metadata, same request
  assert.equal(paint()[1], 'live');
  assert.ok(drawn.some(t => t.s.includes('Needs approval · 1m')));
  assert.ok(messages.every(m => !m.line));
});

test('a spoken nudge leaves the knock, the waiting desk and the next finish in place', t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const {w, state, paint} = testWindow(), [a,b] = work(2);
  w.reduced.matches = false;
  w.update({rows:[a,wait(b,17)], waiting:1, watched:a.id}, true);
  state({attn:{id:17}});
  now += 2200;
  w.state('{"t":"do","id":4,"name":"react","play":"if_free","args":{"attn":17,"say":{"take":"psst"}}}');
  assert.equal(paint()[1], 'live');
  assert.equal(w.headSince, 1000);
  // The resolved state and the new finish can arrive before the old ended.
  state({});
  w.update({rows:[a,finish(b)], watched:a.id, owners:{5:b.id}}, true);
  w.state('{"t":"do","id":5,"name":"task_complete","args":{"outcome":"success"}}');
  assert.equal(paint()[1], 'live');
  w.event('{"t":"ev","kind":"ended","data":{"id":4}}');
  assert.equal(paint()[1], 'live');
});

test('quiet tools and chat stages stay white and never become human requests', () => {
  const {w, paint, state, drawn, messages} = testWindow(), [a,b] = work(2);
  state({when:['tier2']});
  for (const [act, label] of [['waiting','Waiting on a tool'], ['chat_lean','Chatting'], ['tool_use','Typing']]) {
    w.update({rows:[{...a, act}, b]}, true);
    assert.equal(paint()[0], frameAt(workStrips[act === 'tool_use' ? 'tier2' : act], 1200));
    assert.ok(drawn.some(t => t.s.includes(label) && t.ink === colors.working));
    assert.ok(!drawn.some(t => t.ink === colors.waiting));
  }
  assert.ok(messages.every(m => !m.line));
});

test('a request stays yellow while another desk quietly goes from a white label to tea', () => {
  assert.deepEqual([colors.working, colors.waiting, colors.done, restPlate],
    ['#ffffff', '#ffda38', '#a5c7b1', '#29332f']);
  const {w, drawn, fills, frames, messages} = testWindow();
  const rows = work(9).map((r, i) => ({ ...r, title:'Job ' + i }));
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
  assert.equal(frames[0], stills.tea.first);
  assert.equal(frames[1], frameAt(holds.question, 1000));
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
  assert.deepEqual(frames, ['live']);
  w.touch(250, 170);
  w.release();
  assert.deepEqual(messages.filter(m => m.pet), [{desk:a.id, pet:'poke'}]);
  assert.ok(messages.every(m => !m.line));
  tap(w, 251, 345);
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
  assert.equal(frames.at(-1), 'live');
  assert.ok(messages.at(-1).log.includes('tea=1'));
  w.touch(250, 370);
  w.release();
  assert.ok(messages.every(m => !m.line));
  w.update({rows:[wait(work(1)[0], 2)], waiting:1}, true);
  assert.equal(w.demo, null);
  assert.equal(w.draw(), false);
});

test('five desks lead with feedback, nine with permission, and queued desks stay silent', t => {
  let now = 0;
  t.mock.method(performance, 'now', () => now);
  for (const [n, first, second] of [[5, 'question', 'approve'], [9, 'approve', 'question']]) {
    const {w, paint, messages} = testWindow();
    w.reduced.matches = false;
    w.update({rows:work(1)}, true);
    w.preview(n);
    now += 850;
    paint();
    now += 900;
    assert.equal(paint()[1], frameAt(openings[first], 900));
    assert.equal(paint()[3], holds[second].first);
    now += 6450;
    if (n === 9) assert.equal(paint()[6], holds.plan.first);
    now += 12650;
    assert.equal(paint()[1], reminders[first].first);
    assert.ok(messages.every(m => !m.line && !m.pet));
  }
});

test('renaming a waiting desk refreshes the caption, not its knock, open target or status', () => {
  const {w, drawn, messages} = testWindow();
  const [a,b] = work(2), pending = wait({...b, title:'Shipping', shortName:'Store'}, 1);
  w.update({rows:[a,pending]},true);
  const since = w.live.rows[1].since;
  assert.ok(w.draw());
  assert.ok(drawn.some(t=>t.s==='Shipping'));
  drawn.length = 0;
  w.update({rows:[{...pending, title:'Freight'},a]},true);
  assert.ok(w.draw());
  assert.equal(w.live.rows[1].since, since);
  assert.equal(w.live.focus, b.id);
  assert.ok(drawn.some(t=>t.s==='Freight' && t.y===344));
  assert.ok(drawn.some(t=>t.s.includes('Question') && t.ink===colors.waiting));
  assert.ok(!drawn.some(t=>t.s==='Shipping'));
  const caption = drawn.find(t=>t.s==='Freight');
  assert.equal(w.hit(caption.x, caption.y), b.id);
  assert.equal(w.hit(251,344), 'open/101');
  assert.equal(messages.length,1);
  assert.doesNotMatch(messages[0].log,/Shipping|Freight|Store/);
});

test('short names only select, title picks the exact live row and stale taps do nothing', () => {
  const {w, paint} = testWindow(), [a, b] = work(2), d = w.live;
  w.update({rows:[a,b]}, true);
  paint();
  const log = [];
  w.say = m => log.push(JSON.parse(m.line));
  const click = (x,y) => {w.touch(x,y);w.release()};
  click(380,246);
  click(380,246);
  assert.equal(d.focus,b.id);
  assert.equal(d.pinned,null);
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

function autoWindow(t, random = () => 0) {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const ctx = testWindow(), {w, state} = ctx;
  w.auto = new AutoView(random);
  w.automatic = true;
  w.reduced.matches = false;
  state({vol:4, busy:2});
  const update = (rows, extra = {}) => w.update({rows, workSoundsAllowed:true, ...extra}, true, now);
  return {...ctx, update, at:n => { now = n }};
}

test('Auto follows a fresh result, preserving the selection, clock, seats and keyboard mix', t => {
  const {w, paint, views, update, at, messages} = autoWindow(t);
  const [a,b,c] = work(3), done = {...finish(b), finishedAt:2000};
  update([a,b,c]); paint();
  at(2000); update([a,done,c]); paint();
  assert.equal(w.spot.id, b.id);
  const box = w.spot.box;
  at(2200); update([c,a,{...done, title:'New title'}]);
  assert.equal(paint().length, 1);
  assert.ok(w.spot.box.w > box.w);
  const audible = w.soundingDesks(2200), keys = new DesktopKeys();
  assert.deepEqual(audible, w.live.page);
  keys.contact(audible, 1200, 2200);
  assert.deepEqual([...keys.desks.keys()], [a.id,c.id]);
  assert.equal(w.spot.at, 2000);
  assert.equal(w.spot.until, 4200);
  assert.equal(w.live.pinned, null);
  assert.equal(w.live.focus, a.id);
  at(4210); assert.equal(paint().length, 3);
  assert.equal(w.spot, null);
  assert.deepEqual(w.live.rows.map(r => r.id), [a.id,b.id,c.id]);
  assert.deepEqual(views, [{focus:false,canFocus:true}]);
  at(6400); paint(); assert.equal(w.spot.kind, 'break');
  at(9000); paint(); assert.equal(w.spot, null);
  assert.ok(messages.every(m => !m.line));
});

test('Auto skips history, stops, chats, late results and off-page work, and collapses bursts', t => {
  const {w, update, at, paint} = autoWindow(t);
  const rows = work(10), [a,b,c,d,e,f,g,h,i,j] = rows;
  update([finish(a),{...b,workKind:'chat'},c,d,e,f,g,h,i,j]); paint();
  assert.equal(w.spot, null);
  at(5000);
  const prior = [finish(a),finish(b),finish(c,'stopped'),{...finish(d),finishedAt:2000}];
  update([...prior,e,f,g,h,i,finish(j)]); paint();
  assert.equal(w.spot, null);
  at(5200); update([...prior,finish(e),finish(f,'failed'),g,h,i,finish(j)]); paint();
  assert.equal(w.spot.id, f.id);
  assert.equal(w.spot.until, 7700);
  at(8000); update([...prior,finish(e),finish(f,'failed'),finish(g),h,i,finish(j)]); paint();
  assert.equal(w.spot, null);
  at(9600); paint(); assert.equal(w.spot, null);
});

test('Auto yields to the real front request, once per handoff, even if the roster arrives first', t => {
  const {w, update, at, paint, state} = autoWindow(t);
  const [a,b,c] = work(3), approval = wait(b,8,'approve'), question = wait(c,9);
  update([a,b,c]); paint();
  at(2000); update([finish(a),b,c]); paint(); assert.equal(w.spot.id, a.id);
  at(2300); update([finish(a),approval,question]); paint(); assert.equal(w.spot, null);
  state({attn:{id:8}}); paint();
  assert.equal(w.spot.kind, 'approve');
  assert.equal(w.spot.until, 5900);
  at(6000); state({attn:{id:8}}); paint(); assert.equal(w.spot, null);
  state({attn:{id:9}}); update([finish(a),b,question]); paint();
  assert.equal(w.spot.id, c.id);
  assert.equal(w.spot.kind, 'question');
  assert.equal(w.spot.until, 9000);
  at(6200); update([finish(a),b,c]); state({}); paint(); assert.equal(w.spot, null);
  state({attn:{id:10}}); paint(); assert.equal(w.spot, null);
  update([a,wait(b,10,'plan'),c]); paint(); assert.equal(w.spot.kind, 'plan');
});

test('Auto returns to the waiting desk at eight seconds and follows the single approval climb', t => {
  const {w, update, at, paint, state, drawn, messages} = autoWindow(t);
  const rows = work(9);
  rows[5] = {...wait(rows[5],71,'approve'),requestedAt:1000,checkInAt:9000};
  const refresh = () => { state({attn:{id:71}}); update(rows); paint(); };
  refresh();
  assert.equal(w.spot.kind,'approve');
  at(5000); paint(); assert.equal(w.spot,null);
  at(8999); refresh(); assert.equal(w.spot,null);
  at(9000); paint(); assert.equal(w.spot.kind,'check-in');
  at(9300); rows[5].title = 'New title'; refresh();
  assert.equal(w.spot.id,rows[5].id);
  assert.equal(w.spot.at,9000);
  assert.ok(drawn.some(v => v.s === 'Still waiting for you!'));
  assert.ok(drawn.some(v => v.s === 'New title'));
  assert.equal(w.live.pinned,null);
  at(12600); paint(); assert.equal(w.spot,null);
  at(21000); refresh(); assert.equal(w.spot.kind,'climb');
  at(23500); refresh(); assert.equal(w.spot.id,rows[5].id);
  at(29100); paint(); assert.equal(w.spot,null);
  for (let n=30000;n<=180000;n+=5000) {
    at(n); refresh(); assert.equal(w.spot,null);
  }
  assert.ok(messages.every(m => !m.line && !m.pet));
});

test('a handoff gets its own check-in despite an older wait, and a reply cuts it short', t => {
  const {w, update, state, paint, at} = autoWindow(t);
  const [a,b] = work(2);
  const first = {...wait(a,4,'approve'),checkInAt:9000};
  const second = {...wait(b,5),requestedAt:1000};
  update([first,second]); state({attn:{id:4}}); paint();
  at(8999); update([a,second]); paint(); assert.equal(w.spot,null);
  at(9000); state({attn:{id:5}}); update([a,{...second, checkInAt:17000}]); paint();
  assert.equal(w.spot.kind,'question');
  at(16999); paint(); assert.equal(w.spot,null);
  at(17000); paint(); assert.equal(w.spot.kind,'check-in');
  assert.equal(w.spot.id,b.id);
  at(17001); state({}); paint(); assert.equal(w.spot,null);
  update([a,b]); at(21000); paint(); assert.equal(w.spot,null);
});

test('no repeat zoom for a replay, a missed check-in, manual Focus or a silenced presentation', t => {
  const {w, update, at, state, paint} = autoWindow(t);
  const [a,b] = work(2);
  let id = 10;
  for (const mode of ['replay','late','focus','fleet','reduce','call','away','touch','page']) {
    const start = id++ * 35000;
    const question = {...wait(b,id),checkInAt:mode === 'replay' ? undefined : start+8000};
    const rows = mode === 'page' ? [a,question,...work(10).slice(2)] : [a,question];
    at(start); state({attn:{id}}); update(rows); paint();
    at(start+4500); paint();
    if (mode === 'focus' || mode === 'fleet') w.view(mode);
    if (mode === 'reduce') w.reduced.matches = true;
    if (mode === 'call') state({attn:{id},when:['oncall']});
    if (mode === 'away') update([a,wait(b,id)]);
    if (mode === 'touch') w.touch(250,340);
    if (mode === 'page') w.live.nextPage(1);
    at(start+(mode === 'late'? 10000:8000)); paint(); assert.equal(w.spot,null,mode);
    if (mode === 'focus' || mode === 'fleet') w.view('auto');
    if (mode === 'touch') w.down = null;
    if (mode === 'page') w.live.nextPage(-1);
    at(start+10500); w.reduced.matches=false; state({attn:{id}}); update(rows); paint();
    assert.equal(w.spot,null,mode);
    at(start+20000); paint(); assert.equal(w.spot,null,mode);
  }
});

test('the Waiting for you preview is silent, bounded and yields to real input', t => {
  const {w, update, state, paint, at, messages} = autoWindow(t);
  const [a,b] = work(2);
  update([a,b]); w.preview(-2);
  for (const [elapsed,kind] of [[0],[1500,'approve'],[6000],[9500,'check-in'],[14000],[21500,'climb'],[29500]]) {
    at(1000+elapsed); paint();
    assert.equal(w.spot?.kind,kind,String(elapsed));
    assert.deepEqual(w.soundingDesks(1000+elapsed),[]);
  }
  at(31000); state({busy:2}); paint(); assert.equal(w.demo,null);
  w.preview(-2); paint();
  update([a,wait(b,4)]); state({attn:{id:4}}); paint();
  assert.equal(w.demo,null);
  assert.equal(w.spot.id,b.id);
  assert.ok(messages.every(m => !m.line && !m.pet));
});

test('Auto routes the yellow count from the enlarged request and never replays a transient roster gap', t => {
  const {w, update, state, paint, at} = autoWindow(t);
  const [a,b] = work(2);
  const first = wait(a,1,'approve'), second = wait(b,2);
  update([first,second]); state({attn:{id:1}}); paint();
  at(1500); update([a,second]); paint(); assert.equal(w.spot,null);
  update([first,second]); paint(); assert.equal(w.spot,null);
  tap(w,55,352); // Select the first desk while the board moves on.
  state({attn:{id:2}}); paint();
  assert.equal(w.spot.id,b.id); assert.equal(w.live.focus,a.id);
  tap(w,w.waitHit.x+5,24);
  assert.equal(w.spot,null);
  assert.equal(w.live.focus,a.id);
});

test('Auto requires an exact acknowledgement owner and rolls only once per gesture', t => {
  let rolls = 0;
  const {w, update, paint} = autoWindow(t, () => ++rolls === 1 ? .61 : .59);
  const [a,b] = work(2);
  const thank = id => w.state(JSON.stringify({t:'do',id,name:'react',args:{clip:'ack-glow'}}));
  const end = id => w.event(JSON.stringify({t:'ev',kind:'ended',data:{id}}));
  update([a,b], {watched:a.id}); thank(7); paint(); assert.equal(rolls, 0);
  update([a,b], {owners:{7:b.id}}); paint(); paint(); assert.equal(rolls, 1);
  assert.equal(w.spot, null); end(7);
  update([a,b], {owners:{8:b.id}}); thank(8); paint();
  assert.equal(w.spot.kind, 'thanks'); assert.equal(w.spot.id, b.id);
  end(8); paint(); assert.equal(w.spot, null);
});

test('Auto samples real speaking workers and spaces out optional close-ups', t => {
  const {w, update, paint, at, state} = autoWindow(t);
  const [a,b] = work(2);
  update([a,b]); state({busy:2,pic:{}}); paint(); assert.equal(w.spot, null);
  const speak = id => { w.voices = {playing:[{id}]}; paint() };
  speak(b.id); assert.equal(w.spot.id, b.id); assert.equal(w.spot.kind, 'work');
  at(4000); speak(a.id); assert.equal(w.spot, null);
  at(46010); state({busy:2}); paint(); assert.equal(w.spot, null);
  speak(a.id); assert.equal(w.spot.id, a.id);
});

test('Auto can celebrate behind a result card without showing a foreign frame or interrupting for a break', t => {
  const {w, paint, update, at, state} = autoWindow(t);
  const [a,b] = work(2);
  update([a,b]); paint();
  at(2000); state({card:{k:'r',t:'Done'}});
  update([a,finish(b)], {watched:a.id});
  assert.equal(paint().at(-1),'live');
  assert.equal(w.focusRig.id,b.id);
  assert.equal(w.liveDesk(),undefined);
  assert.equal(w.spot.id,b.id);
  at(2300); state({show:{i:1,h:'Result'}}); paint();
  assert.equal(w.spot.kind,'done');
  at(6400); paint(); assert.equal(w.spot,null);
});

test('Auto stays still in Fleet, Focus, sleep, calls and Reduce Motion without catching up', t => {
  const {w, update, at, state} = autoWindow(t);
  const [a,b] = work(2);
  for (const mode of ['fleet','focus','reduce','sleep','call','talk','dark']) {
    at(1000); state({}); update([a,b]); w.draw();
    if (mode === 'fleet' || mode === 'focus') w.view(mode);
    if (mode === 'reduce') w.reduced.matches = true;
    if (mode === 'sleep') state({base:'asleep'});
    if (mode === 'call') state({when:['oncall']});
    if (mode === 'talk') w.listening = true;
    if (mode === 'dark') w.backlight = 0;
    at(3000); update([a,finish(b)]); w.draw();
    assert.equal(w.spot, null, mode);
    if (mode === 'focus') assert.equal(w.live.pinned, a.id);
    w.reduced.matches = false; w.backlight = 255; w.listening = false;
    if (mode === 'fleet' || mode === 'focus') w.view('auto');
    at(3200); state({}); w.draw(); assert.equal(w.spot, null, mode);
  }
});

test('the enlarged desk owns touches, title and Focus, with no tap through a changing shot', t => {
  const {w, update, paint, at, messages, views} = autoWindow(t);
  const [a,b] = work(2);
  let now = 1000;
  const show = () => {
    at(now); update([a,b]); paint();
    at(now+500); update([a,finish(b)]); paint();
    at(now+800); paint(); assert.equal(w.spot.id, b.id); now += 5000;
  };
  show(); tap(w, 145, 158);
  assert.ok(w.live.rows[1].pet); assert.ok(!w.live.rows[0].pet);
  show(); w.touch(250,344); update([a,b]); w.release();
  assert.ok(messages.every(m => !m.line));
  show(); tap(w, 250,344);
  assert.deepEqual(messages.filter(m => m.line).map(m => JSON.parse(m.line).data.id), [b.id]);
  show(); tap(w,346,383); paint();
  assert.equal(w.live.pinned, b.id);
  assert.equal(views.at(-1).focus, true);
  w.view('auto'); paint(); assert.equal(w.live.pinned, null);
});

test('the silent Auto rehearsal leaves live sessions alone and stops on real attention', t => {
  const {w, update, state, at, paint, messages} = autoWindow(t);
  const [a,b] = work(2);
  update([a,b]); w.preview(-1);
  for (const [elapsed,kind] of [[0],[2000,'done'],[4300],[6000,'approve'],[10000],[10800,'work'],
    [14000,'question'],[18000],[19000,'failed'],[23400,'done'],[24000,'done'],[26100],[27800,'break']]) {
    at(1000+elapsed); paint();
    assert.equal(w.spot?.kind, kind, String(elapsed));
    assert.deepEqual(w.soundingDesks(1000+elapsed), []);
  }
  at(31000); state({busy:2}); paint();
  assert.equal(w.demo, null);
  assert.equal(w.desks.focus, a.id);
  w.preview(-1); paint();
  update([a,wait(b,77)]); state({attn:{id:77}}); paint();
  assert.equal(w.demo, null); assert.equal(w.spot.id,b.id);
  assert.ok(messages.every(m => !m.line));
});

test('only the view buttons zoom, and the focused title opens the exact thread', () => {
  const {w, frames, drawn, fills, messages} = testWindow(), [a, b] = work(2);
  a.title = 'Front end';
  b.title = 'Back end';
  w.update({rows:[a, b]}, true);
  assert.ok(w.draw());
  assert.equal(drawn.find(t => t.s === 'Focus').ink, '#eff6fd');
  assert.equal(fills.at(-1), '#22282d');
  tap(w, 380, 120);
  assert.equal(w.live.focus, b.id);
  assert.equal(w.live.pinned, null);
  tap(w, 381, 121);
  assert.equal(w.live.pinned, null);
  tap(w, 346, 383);
  frames.length = drawn.length = 0;
  assert.ok(w.draw());
  assert.equal(frames.length, 1);
  assert.ok(drawn.some(t => t.s === b.title));
  assert.equal(w.live.pinned, b.id);
  tap(w, 55, 352);
  assert.equal(w.live.pinned, a.id);
  assert.equal(w.live.focus, a.id);
  tap(w, 447, 352);
  assert.equal(w.live.pinned, b.id);
  tap(w, 250, 344);
  tap(w, 250, 160);
  tap(w, 250, 160);
  assert.equal(w.live.pinned, b.id);
  tap(w, 145, 24);
  frames.length = drawn.length = 0;
  assert.ok(w.draw());
  assert.equal(frames.length, 2);
  assert.ok(drawn.some(t => t.s === a.title));
  assert.ok(drawn.some(t => t.s === b.title));
  assert.equal(w.live.pinned, null);
  assert.equal(w.live.focus, b.id);
  assert.deepEqual(messages.filter(m => m.line).map(m => JSON.parse(m.line)),
    [{t:'ev',kind:'drawer',did:'pick',data:{id:b.id}}]);
});

test('a live desk recovers from pokes, enjoys strokes and varies its face with context', () => {
  const {moods, lasting} = createRequire(import.meta.url)('../../characters/boop/character.json');
  const known = new Set(moods.map(m=>m.id));
  const rig = new FocusRig(null,assert.fail);
  rig.id = 1;
  const pokes = {at:0,pressure:4,face:'surprised'};
  const sweep = ({mood='calm',feelings,previous=pokes,at=150,run=1} = {}) => {
    const counts = {upset:0,warm:0,play:0,faces:new Set()};
    for (let i=0; i<200; i++) {
      const pet = {at,run};
      rig.random = () => (i + .5)/200;
      rig.react(1,pet,previous,mood,feelings);
      assert.ok(known.has(pet.face));
      if (mood === 'calm' && !feelings) {
        assert.notEqual(pet.face,previous.face);
        assert.notEqual(pet.face,mood);
      }
      counts.faces.add(pet.face);
      if (['annoyed','grumpy','angry'].includes(pet.face)) counts.upset++;
      if (pet.face === 'affectionate') counts.warm++;
      if (pet.face === 'mischievous') counts.play++;
    }
    return counts;
  };
  const repeated = sweep({run:3}), rested = sweep({at:18000});
  assert.ok(repeated.upset > rested.upset + 80 && repeated.upset < 200);
  assert.ok(repeated.faces.has('angry') && !rested.faces.has('angry'));
  assert.ok(sweep({at:18000,mood:'angry'}).upset > rested.upset);
  assert.ok(sweep({at:18000,feelings:{cross:1,tense:1}}).upset > rested.upset);
  assert.ok(sweep({feelings:{temperament:'grumpy'}}).upset >
    sweep({feelings:{temperament:'gentle'}}).upset);
  assert.ok(sweep({feelings:{temperament:'cheeky'}}).play > repeated.play);
  const stroke = sweep({run:0});
  assert.ok(stroke.faces.size >= 4 && stroke.upset === 0);
  assert.ok(sweep({run:0,feelings:{lonely:1,company:1}}).warm > stroke.warm);
  // Even conflicting snapshots, provocative personalities and repeated
  // pokes cannot overrule a non-neutral resting mood.
  const feelings = {temperament:'provocative',playful:1,happy:1,sad:1,cross:1};
  for (const {id,levels} of lasting) {
    if (id === 'calm') continue;
    for (const mood of new Set(levels ?? [id])) {
      const taps = sweep({mood,feelings,run:5}), strokes = sweep({mood,feelings,run:0});
      if (levels) {
        assert.deepEqual([...taps.faces],[mood]);
        assert.deepEqual([...strokes.faces],[levels[Math.max(0,levels.indexOf(mood)-1)]]);
      } else {
        const allowed = moods.filter(m => (m.settles || m.id) === id).map(m => m.id);
        for (const {faces} of [taps,strokes]) {
          for (const face of faces) assert.ok(allowed.includes(face),mood+' → '+face);
          if (allowed.length > 1) assert.ok(faces.size > 1);
        }
      }
    }
  }
  assert.deepEqual([...sweep({feelings:{sad:.5,cross:1}}).faces],['sad']);
  const settling = {at:900,run:0};
  rig.react(1,settling,{at:800,face:'curious'},'calm',{cross:.5});
  assert.equal(settling.face,'annoyed');
  const pet = {at:300,run:0};
  rig.react(1,pet,pokes,'calm');
  assert.ok(pet.pressure < 1);
});

test('a new mood invalidates a touch before onset, during recoil and on recovery without restarting work', () => {
  const rig=displayRig(), row={id:1,status:'working',since:0,act:'terminal'};
  const messages=[];
  rig.board.send = s => messages.push(JSON.parse(s));
  rig.random = () => .95;
  const draw=(now,mood,feelings) => {
    rig.frame(row,mood,null,2,now,false,feelings);
    return messages.at(-1).mood;
  };
  assert.equal(draw(0,'calm'),'calm');
  const initial=rig.board.frame;
  rig.react(1,{at:10,run:1},null,'calm');
  assert.equal(draw(25,'grumpy'),'grumpy');
  assert.equal(draw(120,'grumpy'),'grumpy');
  assert.equal(rig.expression,null);
  rig.react(1,{at:200,run:0},null,'grumpy');
  assert.equal(draw(320,'grumpy'),'annoyed');
  assert.equal(draw(370,'sad'),'sad');
  rig.react(1,{at:400,run:1},null,'sad');
  assert.equal(draw(510,'calm'),'calm');
  rig.react(1,{at:550,run:1},null,'calm');
  assert.equal(draw(700,'calm'),'pleased');
  assert.equal(draw(740,'calm',{sad:.5}),'sad');
  assert.equal(draw(810,'focused',{sad:.5}),'focused');
  assert.equal(draw(870,'calm'),'calm');
  assert.equal(rig.board.frame,initial);
  assert.ok(messages.every(m => m.base==='working' && m.act==='terminal' && m.vol===0));
});

test('strokes follow a code-selected failure or win until the host chooses a mood', () => {
  const rig=displayRig();
  rig.random=()=>.99;
  for (const [status,rest,age,expected] of [
    ['failed',null,500,'sad'],['done',null,500,'affectionate'],['done','idle-proud',6000,'proud']
  ]) {
    const row={id:1,status,rest,since:0};
    rig.frame(row,'calm',null,0,age);
    const pet={at:age+20,run:0};
    rig.react(1,pet,null,'calm');
    assert.equal(pet.face,expected);
    rig.frame(row,'calm',null,0,age+200);
    assert.equal(JSON.parse(rig.line).mood,expected);
    rig.frame(row,'forlorn',null,0,age+250);
    assert.equal(JSON.parse(rig.line).mood,'forlorn');
    assert.equal(rig.expression,null);
  }
});

test('a signed host Moment takes the selected desk through recoil and hands back its latest face', t => {
  let now=1000;
  t.mock.method(performance,'now',()=>now);
  const {w,paint,state}=testWindow(), [a,b]=work(2);
  w.reduced.matches=false;
  state({mood:'happy',busy:2});
  w.update({rows:[a,b],watched:a.id},true);
  w.live.pinned=w.live.focus=a.id;
  let displayed;
  w.surface.putImageData = frame => displayed=frame;
  paint();
  const rigFrame=w.focusRig.board.frame;
  assert.equal(displayed,rigFrame);
  tap(w,251,145);
  now+=200;
  paint();
  assert.ok(w.focusRig.reacting(now));
  assert.equal(displayed,rigFrame);
  const send = args => w.state(JSON.stringify({t:'do',name:'react',id:7,args}));
  const end = () => w.event(JSON.stringify({t:'ev',kind:'ended',data:{id:7}}));
  send({mood:'happy'});
  paint();
  assert.equal(displayed,rigFrame,'ordinary reaction lets the touch finish');
  end();
  send({mood:'sad',sign:'That hurt'});
  paint();
  assert.notEqual(displayed,rigFrame);
  assert.equal(w.focusRig.expression,null);
  state({mood:'sad',busy:2});
  end();
  paint();
  assert.equal(displayed,rigFrame);
  assert.equal(JSON.parse(w.focusRig.line).mood,'sad');
  assert.equal(w.live.pinned,a.id);
});

test('a pinned worker keeps a silent live body through taps, strokes and peer requests', async t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const {w, paint, state, messages} = testWindow(), [a,b] = work(2);
  const states = [], points = [], powers = [];
  const board = {
    drawNow(){}, power(on) { this.on = on; this.frame = on ? {width:502,height:410} : null; powers.push(on); },
    send(line) { states.push(JSON.parse(line)); },
    touch(x,y) { points.push([x,y]); }, release() { points.push('up'); }
  };
  b.act = 'analyzing';
  let rolls = 0;
  w.focusRig = new FocusRig(async () => board, assert.fail, () => { rolls++; return .63; });
  w.reduced.matches = false;
  state({mood:'focused',busy:2,when:['tier2']});
  w.update({rows:[a,b],watched:a.id},true);
  paint();
  assert.equal(w.focusRig.loading, undefined);
  w.live.pinned = w.live.focus = b.id;
  await w.focusRig.prepare();
  paint();
  now += 200;
  assert.deepEqual(paint(), ['live']);
  assert.equal(states.at(-1).act, 'analyzing');
  assert.deepEqual(states.at(-1).when, ['day','tier2']);
  let previous;
  for (let i=0; i<3; ++i) {
    tap(w,251,145);
    const expected = w.live.rows[1].pet.face;
    assert.ok(expected && expected !== previous);
    previous = expected;
    assert.equal(messages.filter(m => m.pet).at(-1).face, expected);
    now += 220;
    assert.deepEqual(paint(), ['live']);
    assert.equal(states.at(-1).mood, expected);
    assert.equal(states.at(-1).act,'analyzing');
  }
  assert.equal(points[0][0],160);
  assert.ok(points[0][1] > 0 && points[0][1] < 240);
  assert.equal(points.filter(p => p === 'up').length, 3);
  w.touch(180,145); w.touch(280,145); w.release();
  now += 210;
  paint();
  assert.equal(states.at(-1).mood, messages.filter(m => m.pet).at(-1).face);
  assert.equal(rolls,4);
  state({mood:'sad',busy:2});
  now += 110;
  paint();
  assert.equal(states.at(-1).mood,'sad');
  state({mood:'calm',busy:1,attn:{id:42}});
  w.update({rows:[wait(a,42),{...b,act:'terminal'}],watched:a.id},true);
  now += 1500;
  assert.deepEqual(paint(), ['live']);
  assert.equal(states.at(-1).act, 'terminal');
  assert.equal(states.at(-1).mood, 'calm');
  assert.ok(states.every(s => s.vol === 0 && s.t === 'state' && !s.attn && !('feelings' in s)));
  assert.deepEqual(powers,[true]);
  w.touch(214,144);
  w.update({rows:[wait(a,42),wait(b,43)]},true);
  paint(); w.release();
  assert.deepEqual(powers,[true,false,true]);
  assert.equal(w.focusRig.id,b.id);
  assert.equal(states.at(-1).args.clip,'reply-tilt');
  assert.deepEqual(messages.filter(m => m.pet).map(m => [m.desk,m.pet]),
    [[b.id,'poke'],[b.id,'poke'],[b.id,'poke'],[b.id,'stroke']]);
  assert.ok(messages.every(m => !m.line));
});

test('Focus ignores late startup after exit and returns to the main screen if unavailable', async () => {
  const {w,paint,state} = testWindow(), rows = work(2);
  let loads = 0, warnings = 0;
  w.focusRig = new FocusRig(async () => { loads++; return {power:assert.fail}; },assert.fail);
  state({busy:2});
  w.update({rows},true);
  w.live.pinned = w.live.focus = rows[1].id;
  assert.equal(w.draw({width:502,height:410}),false);
  assert.equal(loads,1);
  w.reduced.matches = false;
  assert.equal(w.draw({width:502,height:410}),false);
  w.view('fleet');
  await w.focusRig.loading;
  w.zoom.at -= 200; // The outgoing close-up still needs a live frame.
  paint();
  assert.equal(loads,1);
  assert.ok(w.focusRig.id == null);
  w.focusRig = new FocusRig(async () => { throw Error('unavailable'); }, () => warnings++);
  w.live.pinned = w.live.focus = rows[1].id;
  assert.equal(w.draw({width:502,height:410}),false);
  await w.focusRig.loading;
  assert.equal(w.draw({width:502,height:410}),false);
  assert.equal(w.visible,false);
  assert.equal(warnings,1);
});

test('recorded workers keep their keyboard phase during rapid pokes and strokes', t => {
  let now = 1000;
  t.mock.method(performance, 'now', () => now);
  const {w, messages, paint} = testWindow(), rows = work(2);
  w.reduced.matches = false;
  w.update({rows, watched:100}, true);
  paint();
  const click = (x, count) => { w.touch(x, 160); w.release(count); };
  const working = () => {
    const expected = w.live.rows.map(row => pose(row, now, false, {clock:w.live.workTime(now)}));
    assert.deepEqual(paint(),expected);
  };
  click(120, 1);
  working();
  click(380, 2);
  now += 100;
  click(380, 3);
  working();
  w.update({rows:[rows[1],rows[0]]}, true);
  now += 50;
  click(380, 4);
  working();
  assert.equal(w.live.rows[1].pet.strip,touches.tap_spam);
  now += 3000;
  click(380, 5);
  working();
  w.touch(380,160);
  w.touch(250,160);
  w.touch(380,160);
  w.release();
  working();
  assert.equal(w.live.rows[1].pet.strip,touches.stroke);
  click(380, 6);
  assert.equal(w.live.rows[1].pet.run, 1);
  assert.equal(w.live.focus, 101);
  assert.equal(w.live.pinned, null);
  assert.deepEqual(messages.filter(m => m.pet).map(m => m.pet),
    ['poke','poke','poke','poke','poke','stroke','poke']);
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
  w.state(JSON.stringify({t:'state',base:'working',attn:{id:rows[9].request}}));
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
  assert.deepEqual(frames, ['live']);
  w.touch(250, 344);
  w.update({rows:[wait(c, 1), b], waiting:1}, true);
  w.release();
  assert.equal(w.live.pinned, null);
  assert.equal(w.live.focus, c.id);
  assert.ok(messages.every(m => !m.line));
});

test('rubs belong to the starting desk, only the footer swipe navigates pages and Focus', () => {
  const {w, messages, paint} = testWindow();
  w.update({rows:work(10)}, true);
  paint();
  const swipe = y => { w.touch(402, y); w.touch(80, y); w.release(); };
  swipe(68);
  assert.equal(w.live.focus, 102);
  swipe(345);
  assert.equal(w.live.focus, 109);
  tap(w, 346, 383);
  swipe(170);
  assert.equal(w.live.pinned, 109);
  swipe(345);
  assert.equal(w.live.pinned, 100);
  assert.deepEqual(messages.filter(m => m.pet), [{desk:102,pet:'stroke'}, {desk:109,pet:'stroke'}]);
  assert.ok(messages.every(m => !m.line));
});

test('a knock keeps playing, new requests and disappearing desks cannot redirect a tap', () => {
  const {w, paint, state, messages} = testWindow(), [a,b,c] = work(3);
  w.reduced.matches = false;
  w.update({rows:[a,b]}, true);
  paint();
  w.touch(120,150);
  w.update({rows:[c,b]}, true);
  w.release();
  assert.ok(messages.every(m => !m.pet));
  w.touch(120,150);
  w.update({rows:[wait(c,33),b]},true);
  state({attn:{id:33}});
  w.release();
  assert.equal(paint()[0], 'live');
  assert.equal(w.live.head,33);
  assert.deepEqual(messages.filter(m => m.pet), [{desk:c.id,pet:'poke'}]);
  assert.ok(messages.every(m => !m.line));
});

test('reduced motion preserves poses and a gel pop yields to mute, speech or a new alert', () => {
  const {w, paint, state} = testWindow(), rows = work(2);
  w.update({rows, workSoundsAllowed:true}, true);
  state({vol:3,busy:2});
  const still = [...paint()];
  const pop = [];
  const keys = new DesktopKeys(name => { pop.push(name); return {data:new Float32Array(2000).fill(1)}; });
  const audio = {createBuffer:()=>({getChannelData:()=>new Float32Array(512)})};
  const sound = (speaker=audio) => keys.buffer(w,performance.now(),speaker,512,22050);
  tap(w,120,155);
  assert.deepEqual(paint(), still);
  assert.ok(sound());
  assert.deepEqual(pop,['poke']);
  tap(w,120,155);
  assert.equal(sound(null), null);
  assert.equal(sound(), null);
  tap(w,120,155);
  state({vol:0,busy:2});
  assert.equal(sound(), null);
  state({vol:3,busy:2});
  tap(w,120,155);
  state({vol:3,busy:2,attn:{id:4}});
  assert.equal(sound(), null);
});

test('preview zoom is local and neither disabling Fleet nor returning to one worker leaves a pin', () => {
  const {w, messages} = testWindow(), rows = work(2);
  w.update({rows}, true);
  w.preview(5);
  assert.ok(w.draw());
  tap(w, 100, 100);
  tap(w, 100, 100);
  assert.equal(w.desks.pinned, null);
  assert.ok(messages.every(m => !m.pet));
  tap(w, 346, 383);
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

function rowWindow(t, n=3) {
  const ctx = autoWindow(t), {w,update,paint}=ctx, rows=work(n);
  rows.forEach((r,i)=>{r.shortName='Desk '+i;});
  w.rowEnabled = true;
  const show = data => {update(data);paint();};
  show(rows);
  return {...ctx,rows,show};
}

function dragProbe() {
  const points = [];
  return {points, touch:assert.fail, release:assert.fail,
    drag(x,y) { points.push([x,y]); }, endDrag() { points.push('up'); }};
}

test('a stroke follows the visible gel across both edges of a sign without a contact arc', t => {
  const {w,rows:[a,b],messages,paint,at,update} = rowWindow(t,2);
  w.primary = dragProbe();
  w.ctx.arc = (x,y,r) => assert.notEqual(r,116);
  update([a,b],{watched:a.id});
  at(1600); paint();
  w.touch(245,149); w.touch(195,144);
  assert.equal(w.focusRig.pressed,w.down);
  w.state(JSON.stringify({t:'do',name:'react',id:7,args:{mood:'sad',sign:'That hurt'}}));
  paint();
  assert.equal(w.focusRig.pressed,null);
  assert.equal(w.focusRig.expression,null);
  w.touch(154,144); paint();
  const points = w.primary.points;
  assert.equal(points.length,3);
  assert.ok(points[0][0] > points[1][0] && points[1][0] > points[2][0]);
  w.event(JSON.stringify({t:'ev',kind:'ended',data:{id:7}}));
  paint();
  assert.equal(w.focusRig.pressed,w.down);
  w.release(); paint();
  assert.equal(points.at(-1),'up');
  assert.equal(points.length,4);
  assert.equal(w.focusRig.pressed,null);
  assert.deepEqual(messages.filter(m=>m.pet || m.line).map(m=>[m.desk,m.pet]),[[a.id,'stroke']]);
});

test('a request keeps its place while petted and a replacement never inherits a held stroke', t => {
  const {w,rows:[a,b],messages,state,paint,at,update} = rowWindow(t,2);
  w.primary = dragProbe();
  w.ctx.arc = (x,y,r) => assert.notEqual(r,116);
  const ask = id => {
    state({attn:{id},busy:2});
    update([wait(a,id),wait(b,56)],{watched:a.id});
    paint();
  };
  at(1600); ask(55); at(2400); paint();
  const since = w.headSince;
  w.touch(245,149); paint(); w.touch(154,144); paint(); w.release(); paint();
  assert.equal(w.attention,55);
  assert.equal(w.headSince,since);
  assert.equal(w.live.head,55);
  const points = w.primary.points;
  assert.equal(points.length,3);
  assert.equal(points[2],'up');
  w.touch(245,149); at(2700); ask(57);
  assert.equal(points[4],'up');
  w.touch(154,144); paint(); w.release();
  assert.equal(points.length,5);
  assert.equal(w.attention,57);
  assert.deepEqual(messages.filter(m=>m.pet || m.line),[{desk:a.id,pet:'stroke'}]);
  w.reduced.matches=true; paint();
  w.touch(245,149); paint(); w.release(); paint();
  assert.equal(points.length,5);
});

test('a silent waiting desk uses its own gel and releases it on listening', t => {
  const {w,rows:[a,b],messages,state,paint,at,update} = rowWindow(t,2);
  w.primary = dragProbe();
  const silent = dragProbe();
  Object.assign(w.focusRig.board,silent);
  at(1600); state({attn:{id:55},busy:2});
  update([wait(a,55),wait(b,56)],{watched:a.id}); paint();
  tap(w,w.strip.slots.find(s=>s.row.id===b.id).x,350); paint();
  at(2400); paint();
  assert.equal(w.strip.center,b.id);
  w.touch(245,149); paint(); w.touch(154,144);
  w.listen(true); w.release(); paint();
  assert.equal(silent.points.length,3);
  assert.equal(silent.points[2],'up');
  assert.equal(w.primary.points.length,0);
  assert.ok(!messages.some(m=>m.line || m.pet));
});

test('a roster disappearing mid-drag releases once and waits for a new press', t => {
  const {w,rows:[a,b],messages,paint,at,update} = rowWindow(t,2);
  w.primary = dragProbe();
  at(1600); update([a,b],{watched:a.id});
  w.state(JSON.stringify({t:'do',name:'react',id:7,args:{mood:'sad'}}));
  paint(); w.touch(245,149); w.touch(154,144);
  update([]); update([a,b],{watched:a.id}); paint();
  w.touch(185,141); w.release();
  assert.equal(w.primary.points.length,3);
  assert.equal(w.primary.points.at(-1),'up');
  assert.ok(!messages.some(m=>m.pet || m.line));
  tap(w,245,149);
  assert.equal(messages.filter(m=>m.pet).length,1);
});

test('the linked thread and activity share one block below Boop, clear of pets and thumbnail taps', t => {
  const {w,rows,show,drawn,messages}=rowWindow(t);
  show([{...rows[0],title:'Checkout',act:'tool_use'},rows[1]]);
  assert.ok(drawn.some(d=>d.s==='Checkout' && d.y===248));
  assert.ok(drawn.some(d=>d.s==='Codex · Typing' && d.y===277));
  for (const y of [28,225,296]) tap(w,251,y);
  assert.ok(!messages.some(m=>m.pet||m.line));
  assert.equal(w.strip.hit(251,210),'body');
  assert.equal(w.strip.hit(251,248),'open');
  assert.equal(w.strip.hit(251,277),'open');
  assert.equal(w.strip.hit(251,296),null);
  tap(w,251,277);
  assert.deepEqual(messages.filter(m=>m.line).map(m=>JSON.parse(m.line).data.id),[rows[0].id]);
});

test('the in-screen mode icon expands, updates, dismisses, and yields to higher-priority content', () => {
  const {w,drawn}=testWindow(), reports=[];
  const mode=new ModeIndicator(m=>reports.push(m.modeExpanded)), agenda={y:null};
  const draw=now=>{drawn.length=0;mode.draw(w.ctx,w,agenda,now)};
  const open=now=>{assert.ok(mode.touch(77,49));mode.release(now);draw(now)};
  draw(10); assert.ok(!mode.hit(77,49));
  mode.set('Standard','standard'); draw(20);
  assert.ok(mode.hit(77,49) && !mode.hit(251,49));
  mode.touch(77,49); mode.move(42,80); mode.release(30);
  assert.deepEqual(reports,[]);
  open(100);
  assert.equal(drawn[0].s,'Standard');
  mode.set('Lively · Active','active'); draw(3099);
  assert.equal(drawn[0].s,'Lively · Active');
  draw(3100); assert.equal(drawn.length,0);
  assert.deepEqual(reports,[true,false]);
  w.visible=true; w.strip={}; w.attention=42;
  open(4000); assert.ok(mode.right<306);
  agenda.y=12; draw(4001);
  assert.ok(!mode.hit(77,49)); assert.equal(reports.at(-1),false);
  agenda.y=null; draw(5000); open(5010);
  w.listening=true; draw(5011); assert.ok(!mode.hit(77,49));
  w.listening=false; w.visible=false; draw(5100); assert.ok(!mode.hit(77,49));
  w.attention=null; draw(5200); assert.ok(mode.hit(77,49));
  w.covered=true; draw(5300); assert.ok(!mode.hit(77,49));
});

function powerUpWindow(samples=[0]) {
  const {w,drawn,messages}=testWindow(), agenda={y:null};
  w.reduced.matches=false;
  const mode=new ModeIndicator(m=>messages.push(m),()=>samples.shift() ?? 0);
  const draw=now=>{
    drawn.length=0;
    mode.draw(w.ctx,w,agenda,now);
    return drawn.map(d=>d.s);
  };
  const start=now=>mode.set('Max · Ready','ready','Max mode is on',now);
  return {w,mode,agenda,draw,start,messages};
}

test('a verified power-up lights the badge once, accepts a renamed tier and varies the effect', () => {
  const {mode,draw,start,messages}=powerUpWindow([0,.05,.95]);
  mode.set('Max · Ready','ready'); assert.deepEqual(draw(0),[]);
  for (const [i,word] of ['Ta-da!','Woohoo!','Whoa!'].entries()) {
    const at=100+i*5000;
    start(at); draw(at); draw(at+400);
    mode.set('Max · Active','active','');
    assert.deepEqual(draw(at+1000),[word,'Max mode is on']);
    assert.deepEqual(draw(at+2550),['Max mode is on']);
    assert.deepEqual(draw(at+3200),[]);
    mode.set('Max · Ready','ready');
    assert.deepEqual(draw(at+4300),[]);
  }
  assert.deepEqual(messages,[true,false,true,false,true,false].map(modeExpanded=>({modeExpanded})));
});

test('a celebration defers briefly to cards or input, cancels on interruption and never replays stale news', () => {
  const {w,mode,agenda,draw,start,messages}=powerUpWindow();
  agenda.y=0; start(0); draw(10);
  agenda.y=null; w.live.rows=[{status:'waiting',request:0}]; draw(300);
  w.live.rows=[]; w.listening=true; draw(1100);
  assert.deepEqual(messages,[]);
  w.listening=false; draw(1800);
  assert.ok(draw(2600).includes('Max mode is on'));
  w.attention=7; assert.deepEqual(draw(2700),[]);
  w.attention=null; assert.deepEqual(draw(3100),[]);
  w.covered=true; start(4000); draw(4100);
  w.covered=false; draw(16000); draw(17000);
  start(18000); mode.set('Standard','standard'); draw(18001);
  start(19000); mode.reset(); draw(19100);
  start(20000); w.backlight=0; draw(20100); w.backlight=255; draw(20200);
  assert.deepEqual(messages,[{modeExpanded:true},{modeExpanded:false}]);
  start(21000); draw(21000); mode.set('Max · Partial','trouble');
  assert.deepEqual(draw(22000),[]);
  assert.equal(messages.at(-1).modeExpanded,false);
});

test('reduced motion shows a still announcement and tapping restores the exact live status', () => {
  const {w,mode,draw,start,messages}=powerUpWindow();
  w.reduced.matches=true;
  w.ctx.createRadialGradient=w.ctx.createLinearGradient=assert.fail;
  start(0);
  assert.deepEqual(draw(0),['Max mode is on']);
  assert.deepEqual(draw(1200),['Max mode is on']);
  assert.ok(mode.touch(77,49)); mode.release(1300);
  assert.deepEqual(draw(1350),['Max · Ready']);
  assert.ok(!mode.touch(251,196));
  assert.deepEqual(draw(1400),[]);
  assert.deepEqual(messages,[{modeExpanded:true},{modeExpanded:false}]);
});

test('full titles scroll under fixed hit targets across polls and restart on selection or rename', t => {
  const {w,rows,at,show,paint,drawn,messages} = rowWindow(t);
  const [a,b,c]=rows;
  a.title='Future Research Workbench / Architect';
  a.shortName='Personality';
  b.title='【Buddygotchi】Architect';
  b.shortName='Architect 2';
  c.title='FR Backend';
  c.shortName='Backend';
  show(rows);
  const pos = (title,y=248) => drawn.find(d=>d.y===y && d.s===title).x;
  const start=pos(a.title), mini=pos(a.title,374), backend=pos(c.title,374);
  const bounds=[w.strip.left,w.strip.right];
  assert.ok(!drawn.some(d=>rows.some(r=>r.shortName===d.s)));
  at(2300); paint();
  assert.equal(pos(a.title),start);
  at(3800); show([c,b,{...a,act:'terminal'}]);
  assert.ok(pos(a.title)<start && pos(a.title,374)<mini);
  assert.equal(pos(c.title,374),backend);
  assert.deepEqual([w.strip.left,w.strip.right],bounds);
  at(4700); paint();
  const end=pos(a.title);
  assert.equal(end,start-(a.title.length*12-354));
  at(5300); paint();
  assert.equal(pos(a.title),end);
  tap(w,251,248);
  assert.equal(JSON.parse(messages.find(m=>m.line).line).data.id,a.id);
  tap(w,w.strip.slots.find(s=>s.row.id===b.id).x,350);paint();
  assert.equal(pos(b.title),251);
  tap(w,w.strip.slots.find(s=>s.row.id===a.id).x,350);paint();
  assert.equal(pos(a.title),start);
  at(8700); paint(); assert.ok(pos(a.title)<start);
  a.title='Future Research Workbench / Infrastructure';
  show(rows);
  assert.equal(pos(a.title),start);
  assert.ok(messages.every(m=>!JSON.stringify(m).includes('Research')));
});

test('reduce motion and calls hold titles, saved aliases cannot mask a title and alerts stay clickable',t=>{
  const {w,rows,drawn,at,show,state,paint}=rowWindow(t);
  const [a,b,c]=rows;
  const title='研发团队 👩🏽‍💻 商品报价整理・チェック 한국어 회의';
  const roster=[wait({...a,title},5),{...b,title:'FR Backend',manualName:true,shortName:'Mine'},{...c,title:'',shortName:'FR'}];
  state({attn:{id:5}});
  show(roster);
  assert.equal(w.strip.hit(364,248),'open');
  assert.equal(w.strip.hit(364,26),'wait');
  assert.equal(w.strip.hit(188,26),null);
  assert.ok(drawn.some(d=>d.s===title && d.y===248));
  assert.ok(drawn.some(d=>d.s==='FR Backend' && d.y===374));
  assert.ok(!drawn.some(d=>d.s==='Mine'));
  assert.ok(drawn.some(d=>d.s==='FR' && d.y===374));
  const caption=()=>drawn.find(d=>d.y===248 && d.s.includes('…'));
  w.reduced.matches=true;paint();
  const still=caption();
  assert.ok(still && still.s.includes('👩🏽‍💻'));
  at(4800); paint(); assert.deepEqual(caption(),still);
  w.reduced.matches=false;state({attn:{id:5},when:['oncall']});paint();
  assert.deepEqual(caption(),still);
});

test('Fleet scrolls a title that cannot fit even on two lines, including a real trailing ellipsis',t=>{
  const {w,rows,drawn,at,show,paint}=rowWindow(t);
  w.view('fleet');
  rows[0].title='Future Research Workbench / Architect · Cross-border checkout research…';
  show(rows);
  const footer=()=>drawn.find(d=>d.s===rows[0].title && d.y===344).x;
  const start=footer();
  at(3900);paint();
  assert.ok(footer()<start);
});

test('the first full-size frame is live through waiting, results, rest, taps and reduced motion', t => {
  const {w,rows,show,paint,at,frames,state} = rowWindow(t);
  const [a,b,c] = rows;
  w.strip.select(b.id,performance.now());
  assert.equal(paint()[0],'live');
  w.view('focus');
  const check = row => {
    show([wait(a,1,'approve'),row,c]);
    assert.equal(frames[0],'live',row.status);
    assert.equal(w.focusRig.id,b.id);
  };
  state({attn:{id:1,kind:'approve'}});
  for (const kind of ['approve','question','plan']) check(wait(b,2,kind));
  check(finish(b));
  at(4800);
  assert.equal(paint()[0],'live');
  w.touch(251,145); w.release();
  assert.equal(paint()[0],'live');
  for (const status of ['failed','stopped','working']) check({...b,status});
  w.reduced.matches=true;
  check(finish(b));
  w.focusRig.failed=true;
  frames.length=0;
  assert.equal(w.draw({width:502,height:410}),false);
  assert.deepEqual(frames,[],'fall through to the primary firmware, never a sheet');
});

test('a singleton last page and both directions of a Fleet zoom keep the enlarged desk live', t => {
  const {w,paint,at}=rowWindow(t,10);
  w.view('fleet');
  w.live.nextPage(1);
  assert.equal(w.live.start,9);
  assert.deepEqual(paint(),['live']);
  w.live.nextPage(-1);
  paint();
  w.rowEnabled=false;
  w.view('focus');
  assert.deepEqual(paint(),['live']);
  at(2000); paint();
  w.view('fleet');
  assert.ok(w.zoom);
  assert.ok(paint().includes('live'));
});

test('local feeling hints are clamped and cleared when an older snapshot arrives', () => {
  const {w}=testWindow(), rows=work(2);
  w.update({rows,feelings:{cross:1.4,tense:-1,tired:Infinity,playful:.8,
    company:'1',temperament:'cheeky',extra:'private'}}, true);
  assert.deepEqual(w.feelings,{happy:0,proud:0,focused:0,cross:1,sad:0,lonely:0,
    company:0,playful:.8,tired:0,tense:0,temperament:'cheeky'});
  w.update({rows,feelings:{temperament:'unknown'}},true);
  assert.equal(w.feelings.temperament,undefined);
  w.update({rows},true);
  assert.ok(Object.values(w.feelings).every(n=>n===0));
});

test('Auto reports a sole watched worker for speech while the primary firmware stays visible', t => {
  const {w,state,at,messages,update}=autoWindow(t), [a,b]=work(2);
  const reported = () => messages.filter(m=>'focusDesk' in m).map(m=>m.focusDesk);
  const board = () => assert.equal(w.draw({width:502,height:410}),false);
  const active = {busy:1,vol:0};
  w.rowEnabled = true;
  state(active);
  update([a],{watched:a.id});
  board(); board();
  assert.deepEqual(reported(),[a.id]);
  w.listen(true);
  board();
  assert.deepEqual(reported(),[a.id]);
  update([b],{watched:b.id});
  board();
  assert.deepEqual(reported(),[a.id,0]);
  w.listen(false);
  board();
  assert.equal(reported().at(-1),b.id);
  for (const blocker of [{card:{}},{show:{}},{list:{}},{base:'idle'},{busy:0},{attn:{id:3}}]) {
    state({...active,...blocker}); board();
    assert.equal(reported().at(-1),0);
    state(active); board();
    assert.equal(reported().at(-1),b.id);
  }
  update([b],{watched:a.id}); board();
  assert.equal(reported().at(-1),0);
  update([b],{watched:b.id}); board();
  at(23000); board();
  assert.equal(reported().at(-1),0);
});

test('focus messages track the displayed desk once and never feature a preview worker', t => {
  const {w,paint,rows,messages,update,at}=rowWindow(t);
  const desks = () => messages.filter(m => 'focusDesk' in m).map(m => m.focusDesk);
  paint(); paint();
  assert.deepEqual(desks(),[rows[0].id]);
  tap(w,w.strip.slots[1].x,350); paint();
  w.view('focus'); paint();
  update(rows.map(r=>({...r,title:'Renamed'}))); paint();
  assert.deepEqual(desks(),[rows[0].id,rows[1].id]);
  w.preview(-1); paint(); at(3300); paint();
  assert.deepEqual(desks(),[rows[0].id,rows[1].id,0]);
  w.preview(0); paint();
  assert.equal(desks().at(-1),rows[1].id);
  w.view('fleet'); paint();
  assert.equal(desks().at(-1),0);
  w.view('auto'); paint();
  assert.equal(desks().at(-1),w.strip.center);
  w.update({rows},false);
  assert.equal(w.draw(),false);
  assert.ok(desks().at(-2)>0 && desks().at(-1)===0);
});

test('Auto uses one center, single tap selects, and repeated pets stay on that ID', t => {
  const {w,paint,drawn,messages,rows,at,show} = rowWindow(t);
  assert.ok(!drawn.some(x=>x.s==='Focus' || x.s.startsWith('‹ Fleet')));
  assert.equal(w.strip.center,rows[0].id);
  const slot=w.strip.slots[1];
  tap(w,slot.x,350); paint();
  tap(w,slot.x,350); paint();
  assert.equal(w.strip.center,rows[1].id);
  assert.equal(w.strip.slots[1].row.id,rows[1].id);
  assert.ok(!messages.some(m=>m.pet || m.line));
  for(const ms of [1100,1300,1500]) {at(ms);tap(w,251,150);paint();}
  assert.equal(w.live.rows[1].pet.strip,touches.tap_spam);
  w.touch(245,149);w.touch(154,144);w.release();
  assert.deepEqual(messages.filter(m=>m.pet).map(m=>[m.desk,m.pet]),
    ['poke','poke','poke','stroke'].map(kind=>[rows[1].id,kind]));
  assert.equal(w.live.pinned,null);
  at(1510); show([...rows,...work(4).slice(3)]);
  assert.equal(w.strip.center,rows[1].id);
  at(3040); paint();
  assert.equal(w.strip.center,103);
  assert.equal(w.strip.slots[0].row.id,103);
  assert.ok(!messages.some(m=>m.line));
  tap(w,251,248);
  assert.deepEqual(messages.filter(m=>m.line).map(m=>JSON.parse(m.line).data.id),[103]);
});

test('drags move workers but never reorder questions, change owners or trigger a touch', t => {
  const {w,show,paint,messages,rows,at} = rowWindow(t,5);
  const order=()=>w.strip.order.map(r=>r.id);
  const colors=()=>Object.fromEntries(w.strip.order.map(r=>[r.id,r.tint]));
  const initial=colors();
  w.touch(w.strip.slots.at(-1).x,355);w.touch(w.strip.slots[0].x,355);w.release();
  paint();
  assert.deepEqual(order(),[104,100,101,102,103]);
  show([...rows].reverse());
  assert.deepEqual(order(),[104,100,101,102,103]);
  assert.deepEqual(colors(),initial);
  at(5000);
  const asking=[rows[0],{...wait(rows[1],42),requestedAt:2000},rows[2],{...wait(rows[3],43),requestedAt:1000},rows[4]];
  show(asking);
  at(5300);paint();
  assert.deepEqual(order().slice(0,2),[103,101]);
  assert.equal(w.strip.center,103);
  w.touch(w.strip.slots[0].x,355);w.touch(w.strip.slots[1].x,355);w.release();
  assert.deepEqual(order().slice(0,2),[103,101]);
  tap(w,370,25);paint();assert.equal(w.strip.center,101);
  assert.deepEqual(colors(),initial);
  assert.ok(!messages.some(m=>m.pet || m.line));
});

test('a disappearing worker cannot pass a tap or thread link to its replacement', t=>{
  const {w,show,messages,rows} = rowWindow(t,4);
  w.touch(250,144);show(rows.slice(1));w.release();
  w.touch(251,248);show(rows.slice(2));w.release();
  w.touch(251,142);show([wait(rows[2],50),rows[3]]);w.release();
  assert.ok(!messages.some(m=>m.pet||m.line));
  assert.equal(w.strip.center,rows[2].id);
});

test('the row reaches every desk, carries a tenth request forward and keeps a manual pin',t=>{
  const {w,show,paint,rows,at,messages}=rowWindow(t,12);
  assert.equal(w.strip.slots.length,9);
  assert.equal(new Set(w.strip.order.map(r=>r.tint)).size,12);
  tap(w,472,338);paint();
  assert.equal(w.strip.page,1);
  assert.equal(w.strip.slots.length,3);
  tap(w,w.strip.slots[1].x,350);paint();
  assert.equal(w.strip.center,110);
  w.view('focus');paint();
  const waiting=rows.map(r=>r.id===109 ? wait(r,80) : r);
  at(3300);show(waiting);
  assert.equal(w.strip.center,110);
  w.view('auto');paint();
  assert.equal(w.strip.center,109);
  assert.equal(w.strip.page,0);
  assert.equal(w.strip.slots[0].row.id,109);
  assert.ok(!messages.some(m=>m.pet||m.line));
});

test('a row preview never opens a real session, and leaving Auto keeps the grid available',t=>{
  const {w,paint,messages}=rowWindow(t);
  w.preview(5);paint();
  tap(w,160,342);paint();tap(w,251,150);tap(w,251,25);paint();
  assert.equal(w.demo,null);
  assert.ok(!messages.some(m=>m.pet||m.line));
  w.view('fleet');paint();assert.equal(w.strip,null);
  w.view('auto');paint();assert.equal(w.strip.slots.length,3);
});

test('Auto returns to a tenth-seat approval for its check-in and climb, even after a manual switch', t => {
  const {w,rows,show,state,paint,at,drawn}=rowWindow(t,10);
  at(2000);
  state({attn:{id:887}});
  const ask = {...wait(rows.at(-1),887,'approve'),requestedAt:2000,checkInAt:10000};
  show([ask,...rows.slice(0,-1)]);
  at(3800);paint();
  const peer=()=>w.strip.slots.find(s=>s.row.id===rows[0].id);
  tap(w,peer().x,350);paint();
  at(6200);paint();assert.equal(w.strip.center,rows[0].id);
  at(10000);paint();
  assert.equal(w.strip.center,ask.id);
  assert.equal(w.spot?.kind,'check-in');
  assert.ok(drawn.some(d=>d.s.includes('Still waiting')));
  at(15000);paint();tap(w,peer().x,350);paint();
  at(22000);paint();assert.equal(w.spot?.kind,'climb');
  assert.equal(w.strip.center,ask.id);
});

test('simultaneous questions and approvals follow request order rather than previous seats', t=>{
  const {w,rows,show,state,paint,at}=rowWindow(t);
  at(2000);state({attn:{id:1}});
  const first={...wait(rows[2],1,'approve'),requestedAt:2000,checkInAt:10000};
  const second={...wait(rows[0],2),requestedAt:2000};
  show([first,second,rows[1]]);
  for (const now of [2200,10000]) {
    at(now);paint();
    assert.equal(w.strip.center,first.id);
    assert.equal(w.spot?.id,first.id);
    assert.equal(w.strip.slots[0].row.id,first.id);
  }
});

test('a peer asking during a thumbnail press takes the center after the gesture',t=>{
  const {w,rows,state,show,paint,at,messages}=rowWindow(t);
  at(2000);w.touch(w.strip.slots[1].x,350);
  state({attn:{id:52}});
  show([wait(rows[2],52),rows[0],rows[1]]);
  w.release();
  at(2500);paint();assert.equal(w.strip.center,rows[1].id);
  at(3800);paint();assert.equal(w.strip.center,rows[2].id);
  at(4800);paint();assert.equal(w.strip.center,rows[2].id);
  assert.ok(!messages.some(m=>m.pet||m.line));
});

test('a manual worker returning to rest yields to the outstanding question',t=>{
  const {w,rows,state,show,paint,at}=rowWindow(t);
  at(2000);state({attn:{id:53}});
  const ask=wait(rows[2],53);
  show([ask,rows[0],rows[1]]);
  at(2600);paint();
  tap(w,w.strip.slots.find(s=>s.row.id===rows[1].id).x,350);paint();
  at(4300);paint();assert.equal(w.strip.center,rows[1].id);
  show([ask,rows[0],finish(rows[1])]);
  at(7600);paint();assert.equal(w.strip.center,ask.id);
});

test('colour stays with a surviving ID across the solo view, and switching back to Auto keeps grid selection',t=>{
  const {w,rows,show,update,paint}=rowWindow(t,3);
  const tint = w.strip.order.find(r=>r.id===101).tint;
  update([rows[1]]); assert.equal(w.draw(),false);
  show(rows.slice(1));
  assert.equal(w.strip.order.find(r=>r.id===101).tint,tint);
  w.view('fleet');paint();tap(w,120,156);paint();
  const selected=w.live.focus;
  w.view('auto');paint();assert.equal(w.strip.center,selected);
});

test('on a full page a drag from Boop to Boop reorders, and arrows still change pages',t=>{
  const {w,paint}=rowWindow(t,11);
  const first=w.strip.slots[0], last=w.strip.slots[5];
  w.touch(first.x,350);w.touch(last.x,345);w.release();
  paint();assert.equal(w.strip.page,0);
  assert.equal(w.strip.order[5].id,first.row.id);
  tap(w,470,337);paint();assert.equal(w.strip.page,1);
});

test('identity dots use the header colour and draw all the original blue poses directly',t=>{
  const {w,fills,rows,show,frames,paint}=rowWindow(t,9);
  const selected=w.strip.slots[4];
  tap(w,selected.x,345);paint();
  assert.equal(w.strip.center,selected.row.id);
  assert.equal(frames.length,10);
  for(const r of w.strip.order) assert.equal(fills.filter(x=>x===r.tint).length,r.id===selected.row.id ? 2 : 1);
  show([wait(rows[3],18),...rows.filter(r=>r!==rows[3])]);
  assert.ok(fills.includes(colors.waiting));
  assert.ok(fills.includes(selected.row.tint));
});

test('a poke can sound over the next key, without losing its clock or bypassing mute',()=>{
  const rows=[{...work(1)[0],id:0}], heard=[];
  const keys=new DesktopKeys(name=>{
    heard.push(name);
    return {data:new Float32Array(4096).fill(.1)};
  });
  const crew={soundingDesks:()=>rows,live:{pace:1,workTime:n=>n},workVolume:5};
  const audio={createBuffer:()=>{const data=new Float32Array(512);return {getChannelData:()=>data};}};
  for(let t=0;t<=300;t+=50) keys.buffer(crew,t,audio,512,22050);
  crew.pokeSound=rows[0].pet={at:330,strip:touches.poked};
  const pop=keys.buffer(crew,330,audio,512,22050).getChannelData(0)[0];
  const both=keys.buffer(crew,350,audio,512,22050).getChannelData(0)[0];
  assert.deepEqual(heard,['poke','keyboard']);
  assert.ok(both>pop);
  assert.equal(keys.desks.get(0).tick,1);
  assert.equal(keys.buffer(crew,370,null,512,22050),null);
  assert.equal(keys.buffer(crew,390,audio,512,22050),null);
});

test('hold to talk stays with the selected live worker from button-down through an incoming request', async t => {
  const {w,rows,update,paint,at,drawn,state,messages} = rowWindow(t);
  const [a,b,c] = rows, commands = [], powers = [], contacts = [];
  const board = {
    drawNow(){}, power(on) { this.on = on; this.frame = on ? {width:502,height:410} : null; powers.push(on); },
    send(line) { commands.push(JSON.parse(line)); },
    touch() { contacts.push('down'); }, release() { contacts.push('up'); }
  };
  b.act = 'analyzing';
  w.focusRig = new FocusRig(async () => board, assert.fail);
  await w.focusRig.prepare();
  update(rows,{watched:a.id});
  tap(w,w.strip.slots[1].x,350); paint();
  paint(); at(3000); paint();
  assert.equal(w.focusRig.id,b.id);
  const original = w.focusRig.started;
  w.touch(240,145);
  w.button(true);
  w.release();
  at(3230);
  state({attn:{id:55},busy:2,vol:5});
  update([wait(c,55),b,a],{watched:a.id});
  paint();
  assert.equal(w.strip.center,b.id);
  assert.ok(!commands.some(m=>m.t==='do'));
  at(3410); w.touch(240,145);
  w.event('{"kind":"talk_on"}');
  paint(); w.release();
  assert.equal(w.focusRig.expression,null);
  const pets = messages.filter(m=>m.pet).length;
  tap(w,251,150); tap(w,251,248); tap(w,w.strip.slots[0].x,350);
  at(6000); paint();
  assert.ok(drawn.some(d=>d.s==='1 needs you'));
  assert.equal(w.strip.center,b.id);
  assert.equal(w.focusRig.started,original);
  assert.deepEqual(contacts,['down','up','down','up']);
  assert.deepEqual(w.soundingDesks(6000),[]);
  assert.equal(messages.filter(m=>m.pet).length,pets);
  assert.ok(!messages.some(m=>m.line));
  assert.deepEqual(powers,[true]);
  assert.deepEqual(commands.filter(m=>m.t==='do').map(m=>m.name),['listening']);
  assert.ok(commands.filter(m=>m.t==='state').every(m=>m.vol===0 && m.act==='analyzing'));
  w.button(false); paint();
  assert.equal(w.strip.center,b.id);
  w.event('{"kind":"talk_off"}'); paint();
  assert.equal(w.strip.center,c.id);
  assert.equal(paint()[0],'live');
  assert.equal(w.focusRig.id,c.id,'use the selected rig while the main board waits for a reply');
  w.state('{"t":"do","id":8,"name":"stop_listening"}');
  assert.ok(paint().includes('live'));
});

test('a short press never starts the mic and release keeps the same warm Focus rig',async t=>{
  const {w,paint,at,rows,show}=rowWindow(t,2);
  const powers=[], sends=[];
  w.view('focus');
  w.focusRig=new FocusRig(async()=>({
    drawNow(){}, power(on) { this.on=on; this.frame={width:502,height:410}; powers.push(on); },
    send(line) { sends.push(JSON.parse(line)); }
  }),assert.fail);
  await w.focusRig.prepare(); paint();
  at(1300); w.button(true); paint(); w.button(false); paint();
  assert.ok(!sends.some(m=>m.t==='do'));
  w.button(true); w.event('{"kind":"talk_on"}');
  at(1800); paint();
  at(9500); show(rows);
  w.button(false); w.event('{"kind":"talk_off"}'); paint();
  assert.equal(w.live.pinned,rows[0].id);
  assert.deepEqual(powers,[true]);
  assert.deepEqual(sends.filter(m=>m.t==='do').map(m=>m.name),['listening','stop_listening']);
  assert.equal(w.focusRig.id,rows[0].id);
  assert.equal(w.focusRig.listening,false);
  assert.ok(w.soundingDesks(9500).length);
});

test('the larger worker keeps the keyboard anchored and lets the listening mic fade out', t => {
  const {w,at,paint}=rowWindow(t);
  at(2000); paint();
  const {bottom,scale}=w.focusRig.bounds;
  w.listen(true); at(2300); paint();
  w.listen(false); at(2500); paint();
  const small=w.focusRig.bounds.scale;
  assert.ok(scale > small*1.08 && scale < small*1.09);
  at(2600); paint();
  assert.ok(w.focusRig.bounds.scale > small && w.focusRig.bounds.scale < scale);
  at(2700); paint();
  assert.deepEqual(w.focusRig.bounds,{cx:251,bottom,scale});
});

test('listening captions follow the selected ID through reduced motion, reorders and roster loss',t=>{
  const {w,rows,paint,drawn,show,at}=rowWindow(t,3);
  const [a,b,c]=rows;
  w.reduced.matches=true;
  tap(w,w.strip.slots[1].x,350); paint();
  w.event('{"kind":"talk_on"}'); at(3100); show([c,b,a]);
  assert.equal(w.strip.center,b.id);
  assert.ok(drawn.some(d=>d.s.startsWith('Listening')));
  show([b]);
  assert.equal(w.strip.center,b.id);
  w.update({rows:[a,c]},true);
  assert.equal(w.draw(),false);
  w.update({rows:[a,b,c]},true);
  assert.equal(w.draw(),false,'no reassignment during the same hold');
  w.event('{"kind":"talk_off"}'); paint();
  assert.ok(!drawn.some(d=>d.s.startsWith('Listening')));
  w.button(true);
  w.update({rows:w.live.rows.filter(r=>r.id!==w.strip.center)},true);
  paint(); w.event('{"kind":"talk_on"}');
  assert.equal(w.draw(),false,'a desk that left during the hold threshold stays gone');
  w.reset();
  assert.equal(w.listening,false);
  assert.equal(w.talkDesk,undefined);
});

test('Mac listening ends on a real reply, explicit stop or timeout, never a nudge or unrelated ended',t=>{
  const {w,paint,drawn,rows,show,at,state}=rowWindow(t,3);
  const command=(id,name,args={})=>w.state(JSON.stringify({t:'do',id,name,args}));
  const start=()=>command(11,'listening');
  const [a,b,c]=rows;
  at(2200); show([wait(a,78),b,c]); state({attn:{id:78}});
  start(); paint();
  assert.ok(drawn.some(d=>d.s.startsWith('Listening')));
  command(42,'react',{say:{},attn:78});
  w.event('{"kind":"ended","data":{"id":11}}'); paint();
  assert.equal(w.listening,true);
  command(12,'react',{say:{},reply:'yes'});
  assert.equal(w.listening,false);
  w.event('{"kind":"ended","data":{"id":12}}');
  start(); command(13,'stop_listening'); paint();
  assert.equal(w.listening,false);
  assert.equal(w.moments.size,0);
  start(); at(41000); state({}); paint();
  assert.equal(w.listening,false);
  w.view('fleet'); paint(); start();
  assert.equal(w.draw(),false,'comparison grid has no large Boop');
});

for (const mode of ['Auto', 'Focus']) {
  test(mode + ' redraws both names on rename and keeps the desk, dot and request clock', t => {
    const {w, rows, paint, show, drawn, fills, at, state, messages} = rowWindow(t);
    const [a,b,c] = rows;
    tap(w, w.strip.slots[1].x, 350); paint();
    if (mode === 'Focus') { w.view('focus'); paint(); }
    const selected = () => w.strip.order.find(r => r.id === b.id);
    const original = selected();
    const rename = (row, title, shortName) => {
      const before = selected();
      show([c, {...row, title, shortName}, a]);
      assert.equal(w.strip.center, b.id);
      assert.equal(w.live.pinned, mode === 'Focus' ? b.id : null);
      assert.equal(selected().title, title);
      assert.equal(selected().started, original.started);
      assert.equal(selected().tint, original.tint);
      assert.equal(selected().since, before.since);
      assert.equal(fills.filter(color => color === original.tint).length, 2);
      assert.deepEqual(drawn.filter(d => d.s === title).map(d => d.y), [248, 374]);
      assert.ok(!drawn.some(d => d.s === shortName));
      assert.ok(!drawn.some(d => d.s === before.shortName));
    };
    at(3200); rename(b, 'Invoice review', 'Invoice');
    at(4000); state({attn:{id:55}});
    const asking = {...wait(selected().source, 55), requestedAt:4000};
    show([asking, a, c]);
    at(10100); rename(asking, '日本报价整理', '报价整理');
    assert.equal(selected().request, 55);
    assert.ok(drawn.some(d => d.s.includes('Needs input · 6s')));
    assert.ok(!messages.some(m => m.pet || m.line));
    tap(w, 251, 248);
    assert.deepEqual(messages.filter(m => m.line).map(m => JSON.parse(m.line).data.id), [b.id]);
  });
}
