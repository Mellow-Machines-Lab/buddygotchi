// Drive the same firmware as the Mac window, without a speaker or a live
// agent. Build the web simulator first, or point BOOP_CREW_DIST at a trial.
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { CrewWindow, Desks } from '../web/crew.js';
import { FocusRig } from '../web/crew-focus.js';
import { climbAt } from '../web/crew-motion.js';

const dist = process.env.BOOP_CREW_DIST || fileURLToPath(new URL('../web/dist/', import.meta.url));
const skip = existsSync(join(dist, 'boop-sim.wasm')) ? false : 'build simulator/web first';
const boop = fileURLToPath(new URL('../../characters/boop/', import.meta.url));
const clips = join(boop, 'rig/clips');
const json = path => JSON.parse(readFileSync(path, 'utf8'));
const state = {t:'state', base:'working', act:'tool_use', mood:'calm', vol:7, busy:3, when:['day']};

async function frozenBoard() {
  const { default: make } = await import(pathToFileURL(join(dist, 'boop-sim.js')));
  const c = await make();
  c.cwrap('sim_env', null, ['string','string'])('BOOP_SIM_FROZEN','1');
  const usb = c.cwrap('sim_usb', null, ['string']);
  function step(input) {
    if (input) usb(JSON.stringify(input) + '\n');
    c._sim_tick();
    const pointer = c._sim_usb_out();
    if (!pointer) return;
    const lines = c.UTF8ToString(pointer).trim().split('\n').map(s => JSON.parse(s));
    for (const line of lines) assert.ok(line.ok !== false && line.t !== 'error', JSON.stringify({input,line}));
    return lines.find(line => line.t === input?.t);
  }
  const clock = freeze => step({t:'dbg.clock', freeze});
  const status = () => step({t:'dbg.state'});
  c._sim_power(1);
  step();
  step({t:'dbg.reset'});
  clock(0);
  step(state);
  return {c, step, clock, status};
}

test('the silent display draws a full panel on the first call for every desk state', {skip}, async t => {
  const { Board } = await import(pathToFileURL(join(dist,'boop-simulator.js')));
  const rig = new FocusRig(() => Board.make(), assert.fail);
  const old = globalThis.ImageData, errors = [], variants = [];
  let snapshot;
  t.after(() => { rig.stop(); globalThis.ImageData = old; });
  globalThis.ImageData = class {
    constructor(width,height) { Object.assign(this,{width,height,data:new Uint8Array(width*height*4)}); }
  };
  await rig.prepare();
  rig.board.addEventListener('line', e => {
    const msg = JSON.parse(e.detail);
    if (msg.ok === false || msg.t === 'error') errors.push(msg);
    if (msg.t === 'dbg.state') {
      variants.push(msg.moment?.variant);
      snapshot = msg;
    }
  });
  const draw = (status, extra={}, age=500, still=false, head=false) => {
    const row = {id:1,status,since:0,...extra};
    const frame = rig.frame(row,'focused',null,2,age,false,{},still,head);
    assert.deepEqual([frame.width,frame.height],[502,410]);
    assert.equal(rig.board.audible,false);
    // Check the gel itself above the status strip, excluding alpha.
    let blue = 0;
    for (let i=2;i<502*328*4;i+=4) if (frame.data[i]>64) blue++;
    assert.ok(blue>1000,JSON.stringify(row));
    return row;
  };
  draw('working');
  for (const kind of ['approve','question','plan']) {
    draw('waiting',{kind,request:1});
    draw('waiting',{kind,request:1},850,false,true);
  }
  for (let win=0;win<4;win++) {
    const row = draw('done',{id:win+1,win});
    assert.equal(variants.length,win+1);
    assert.equal(row.win+1,variants[win]);
  }
  for (const status of ['failed','stopped']) draw(status);
  for (const rest of ['tea','stretch','look-around','melt','idle-proud']) draw('done',{rest},6000);
  draw('working',{id:2},6000,true);
  const held = rig.board.frame.data.slice();
  draw('working',{id:2},7500,true);
  assert.deepEqual(rig.board.frame.data,held);

  // Check both the base state and the firmware's borrowed expression.
  // An old face on a named clip can otherwise outlast a mood change.
  const check=(row,now,mood,listening=false,still=false) => {
    rig.frame(row,mood,null,2,now,listening,{},still);
    snapshot = null;
    rig.board.send('{"t":"dbg.state"}');
    rig.board.drawNow();
    assert.equal(snapshot.mood,mood,row.status);
    assert.equal(snapshot.expr ?? snapshot.mood,mood,row.status);
    return snapshot;
  };
  for (const [status,extra,age] of [
    ['working',{act:'terminal'},500],['waiting',{kind:'question',request:2},500],
    ['done',{},500],['failed',{},500],['done',{rest:'idle-proud'},6000],['done',{rest:'tea'},6000],
  ]) {
    const row={id:5,since:0,status,...extra};
    const first=check(row,age,'grumpy');
    const next=check(row,age+200,'wounded');
    assert.equal(first.moment?.variant,next.moment?.variant,'no replay on mood change');
    check(row,age+350,'lonely');
    if (status==='working') {
      const mic=check(row,age+500,'sad',true);
      assert.equal(mic.moment.anim,'listening');
      assert.equal(mic.act,'terminal');
      assert.equal(check(row,age+650,'forlorn').act,'terminal');
    }
    check(row,age+800,'sad',false,true);
    check(row,age+900,'annoyed',false,true);
  }
  assert.deepEqual(errors,[]);
});

test('visual drag moves the primary gel without acting on a request, sign or card', {skip}, async t => {
  const {Board} = await import(pathToFileURL(join(dist,'boop-simulator.js')));
  const board = await Board.make(), old = globalThis.ImageData;
  t.after(() => { board.power(false); globalThis.ImageData = old; });
  globalThis.ImageData = class {
    constructor(width,height) { Object.assign(this,{width,height,data:new Uint8Array(width*height*4)}); }
  };
  const events = [];
  let snapshot, now;
  board.addEventListener('line', e => {
    const msg = JSON.parse(e.detail);
    if (msg.t === 'dbg.state') snapshot = msg;
    if (msg.t === 'error' || msg.ok === false ||
        (msg.t === 'ev' && ['tap','gesture','card','drawer','agent','talk_on'].includes(msg.kind))) events.push(msg);
  });
  const send = msg => { board.send(msg); board.drawNow(); };
  const advance = ms => {
    for (let i=0; i<ms; i+=40) send({t:'dbg.clock',freeze:now+=40});
  };
  // Measure the centre of the blue gel between the alert banner and desk.
  const centre = () => {
    let sum = 0, count = 0;
    const data = board.frame.data;
    for (let y=94; y<220; y++) for (let x=0; x<502; x++) {
      const p = 4*(y*502+x);
      if (data[p+2]>55 && data[p+2]>data[p]+30) { sum+=x; count++; }
    }
    assert.ok(count>1000);
    return sum/count;
  };
  board.insertCard(readFileSync(join(boop,'voice/voice.bin')));
  for (const scene of ['request','sign','card']) {
    board.power(true,{manual:true});
    send({t:'dbg.reset'});
    now = 0;
    send({...state,
      attn:scene==='request' ? {id:73,agent:'codex',project:'Build',kind:'approve'} : undefined,
      card:scene==='card' ? {a:1,k:'s',t:'Build',d:'2 of 5',at:[1,2]} : undefined});
    advance(1800);
    if (scene==='sign') send({t:'do',id:1,name:'react',play:'now',args:{mood:'sad',sign:'That hurt'}});
    advance(200);
    send({t:'dbg.state'});
    const alert = snapshot.alert, rest = centre();
    const check = () => {
      snapshot = null;
      send({t:'dbg.state'});
      assert.equal(snapshot.touch.down,false);
      assert.equal(snapshot.touch.lifts,0);
      assert.equal(snapshot.touch.last,null);
      assert.equal(snapshot.last_input,null);
      assert.equal(snapshot.audio.playing,false);
      assert.equal(snapshot.audio.out.lines,0);
      assert.deepEqual(events,[]);
      if (scene==='request') {
        assert.equal(snapshot.attn.id,73);
        assert.equal(snapshot.alert,alert);
      } else if (scene==='sign') {
        assert.equal(snapshot.sign,'That hurt');
        assert.equal(snapshot.expr,'sad');
      }
    };
    // A real tap can open a thread or card. A hold past 1 s can dismiss a
    // request. Moving across a card can page it. None belongs to this pull.
    const y = scene==='card' ? 175 : 125;
    board.drag(160,y); advance(40); board.endDrag(); advance(40); check();
    board.drag(160,y); advance(1120); check();
    board.drag(255,y); advance(240); check();
    assert.ok(centre()>rest+10,scene+' moves right');
    board.drag(65,y); advance(240); check();
    assert.ok(centre()<rest-10,scene+' moves left');
    board.endDrag(); advance(400); check();
    assert.ok(Math.abs(centre()-rest)<8,scene+' settles');
    board.power(false);
  }
});

test('Fleet accepts every pack face on its owner and the simulator loads every rig clip', {skip}, async () => {
  const {c, step, clock, status} = await frozenBoard();
  const pack = json(join(boop, 'character.json'));
  const faces = [...new Set(pack.lasting.flatMap(m => m.levels ?? m.id))];
  assert.deepEqual(json(join(dist, 'crew-faces.json')), faces);
  for (const face of faces) assert.ok(existsSync(join(dist, 'crew-' + face + '.png')), face);
  const w = Object.assign(Object.create(CrewWindow.prototype), {live:new Desks(), moments:new Map()});
  const rows = [{id:1,status:'working',act:'working'}, {id:2,status:'done'}];
  w.state(JSON.stringify(state));
  let id = 0;
  for (const {id:mood} of [...pack.moods, ...pack.board_faces]) {
    id++;
    clock(id * 500);
    const msg = {t:'do', id, name:'react', play:'now', args:{mood, who:{agent:'claude',thread:'Build'}}};
    w.update({rows,watched:1,owners:{[id]:2}}, true);
    w.state(JSON.stringify(msg));
    step(msg);
    clock(id * 500 + 200);
    assert.equal(status().expr, mood);
    assert.equal(w.liveDesk()?.id, 2, mood);
    w.event(JSON.stringify({t:'ev',kind:'ended',data:{id}}));
  }
  const files = readdirSync(clips).filter(f => f.endsWith('.json'));
  assert.ok(files.length);
  for (const file of files) {
    clock(++id * 500);
    const name = file.slice(0,-5);
    assert.ok(step({t:'dbg.clip',name})?.ok, name);
    clock(id * 500 + 100);
    assert.ok(c._sim_frame(), name);
  }
});

function insertVoice({c, step, clock}) {
  const voice = readFileSync(join(boop, 'voice/voice.bin'));
  const at = c._sim_card(voice.length);
  c.HEAPU8.set(voice, at);
  c.cwrap('sim_input', null, ['string'])('card in');
  clock(200);
  const hello = step({t:'hello'});
  assert.notEqual(hello.voice, 'none');
  assert.equal(hello.nudge, 2);
}

test('react plays a recorded hello and one timed accent for each greeting or acknowledgement', {skip}, async () => {
  const board = await frozenBoard();
  insertVoice(board);
  const {c, step, clock, status} = board;
  const take = 'sentence.back.already__happy';
  let id = 0, start = 500;
  for (const [clip, effect] of [
    ['greet-peek', /^(peek|hush)-0$/], ['ack-nod', /^(nod|pip)-0$/],
    ['greet-bound', /^return-[012]$/], ['ack-glow', /^thanks-[012]$/],
  ]) {
    const {ms, cues:[[contact]]} = json(join(clips, clip + '.json'));
    clock(start);
    const args = {mood:'happy', clip};
    if (!id) args.say = {take};
    step({t:'do', id:++id, name:'react', play:'now', args});
    let heardVoice = false, heardEffect = false, sentAt;
    for (let elapsed = 20; elapsed <= ms + 600; elapsed += 20) {
      clock(start + elapsed);
      const p = c._sim_sound();
      const {audio} = status();
      if (audio.fx.sent === id && sentAt == null) {
        sentAt = elapsed;
        assert.match(audio.fx.last, effect);
      }
      // Check PCM before the first contact, then on clips with no speech.
      if (p && c.HEAPU8.subarray(p, p + 512).some(sample => sample !== 128)) {
        if (args.say && elapsed < contact) heardVoice = true;
        if (!args.say && sentAt != null) heardEffect = true;
      }
    }
    const {fx, out} = status().audio;
    assert.equal(fx.sent, id, clip);
    assert.ok(Math.abs(sentAt - contact) <= 40, clip);
    assert.ok(args.say ? heardVoice : heardEffect, clip);
    assert.equal(out.lines, 1);
    assert.equal(out.take, take);
    assert.ok(!out.cut && !out.errors && out.out_ms > 100 && out.out_ms === out.plan_ms);
    start += ms + 800;
  }
});

test('only the current question can speak its own line and shared pointer, then a finish can speak again', {skip}, async () => {
  const board = await frozenBoard();
  insertVoice(board);
  const {c, step, clock, status} = board;
  const ask = {...state, attn:{agent:'codex', project:'Build', kind:'question', id:17}};
  let now = 200, id = 0;
  const advance = ms => {
    let heard = false;
    for (let elapsed = 0; elapsed < ms; elapsed += 20) {
      clock(now += 20);
      const p = c._sim_sound();
      if (p && c.HEAPU8.subarray(p, p + 512).some(sample => sample !== 128)) heard = true;
    }
    return heard;
  };
  const speak = (take, attn) =>
    step({t:'do', id:++id, name:'react', play:'if_free', args:{attn, say:{take}}});
  const heardLine = (lines, take) => {
    const {out} = status().audio;
    assert.equal(out.lines, lines);
    assert.equal(out.take, take);
    assert.ok(!out.cut && !out.errors && out.out_ms > 100 && out.out_ms === out.plan_ms);
  };
  const early = 'phrase.mix.question.en002__curious', late = 'phrase.mix.shared.en001__happy';
  step(ask);
  const start = now;
  advance(2200);
  speak(early, 17);
  advance(200);
  step({...ask, attn:{...ask.attn, more:1, project:'Build tools'}});
  assert.ok(advance(2400), 'recorded speech continues through a roster refresh');
  heardLine(1, early);
  assert.equal(status().alert, start, 'a late project name cannot restart the knock');
  speak(late); // ordinary speech
  advance(2400);
  speak(late, 18); // queued behind a different request
  advance(2400);
  heardLine(1, early);
  advance(start + 21000 - now);
  speak(late, 17);
  advance(2600);
  heardLine(2, late);
  assert.equal(status().attn.id, 17);
  step(state);
  speak(early, 17); // the answer beat the nudge to the board
  advance(2600);
  heardLine(2, late);
  const take = 'sentence.win.ta-da__happy';
  step({t:'do', id:++id, name:'task_complete', play:'next', ttl:15000,
    args:{mood:'happy', outcome:'success', turn:0, say:{take}, who:{agent:'codex', thread:'Build'}}});
  assert.ok(advance(5000));
  heardLine(3, take);
});

test('a reminder rings on its own clock and an away desk stays silent', {skip}, async () => {
  const board = await frozenBoard();
  insertVoice(board);
  const {c, step, clock, status} = board;
  let now = 200, seq = 0;
  const ask = {...state, attn:{agent:'codex', project:'Build', kind:'question', id:91}};
  const ring = attn => step({t:'do', id:++seq, name:'react', play:'if_free', args:{attn, ring:true}});
  function hear(ms) {
    let heard = false;
    for (let elapsed = 0; elapsed < ms; elapsed += 20) {
      clock(now += 20);
      const p = c._sim_sound();
      if (p && c.HEAPU8.subarray(p, p + 512).some(sample => sample !== 128)) heard = true;
    }
    return heard;
  }
  step({...ask, vol:0});
  const start = status().alert;
  assert.equal(hear(16000), false);
  step({...ask, vol:0}); // keep the link alive through the quiet second tilt
  assert.equal(hear(11000), false);
  ring(91);
  assert.equal(hear(1000), false);
  step(ask);
  assert.equal(hear(5000), false, 'return alone never replays the opening');
  ring(90);
  assert.equal(hear(1000), false);
  const before = status().audio.fx.sent;
  ring(91);
  assert.ok(hear(1200));
  assert.equal(status().audio.fx.sent, before + 1);
  assert.match(status().audio.fx.last, /^ding-/);
  assert.equal(status().alert, start);
  const take = 'phrase.poke.hey-hey__happy';
  step({t:'do', id:++seq, name:'react', play:'if_free', args:{attn:91, say:{take}}});
  assert.ok(hear(3300));
  assert.equal(status().audio.out.take, take);
  assert.equal(status().audio.out.cut, false);
  assert.equal(status().audio.fx.sent, before + 1);
  step(state);
  ring(91);
  hear(1500);
  assert.equal(status().audio.fx.sent, before + 1, 'answered requests cannot ring');
});

test('permission knocks twice and climbs, feedback taps once, plans only ding, and refreshes never replay', {skip}, async () => {
  const {c, step, clock, status} = await frozenBoard();
  const hits = name => json(join(clips, name + '.json')).cues
    .filter(([,cue]) => cue === 'screen_knock').map(([ms]) => ms);
  const opening = hits('knock');
  const late = hits('knock-climb').map(ms => climbAt + ms);
  assert.deepEqual(opening, [900, 1200]);
  let sent = 0, start = 1000;
  for (const [id, kind, early, repeat] of [
    [21, 'approve', opening, late],
    [22, 'question', [opening[0]], []],
    [23, 'plan', [], []],
    [24, undefined, opening, late], // older senders omit kind
  ]) {
    const heard = [];
    for (let t = 0; t < 29000; t += 20) {
      clock(start + t);
      if (t % 10000 === 0)
        step({...state, attn:{agent:'claude',project:t ? 'Build tools' : 'Build',kind,id,more:t ? 0 : 1}});
      c._sim_sound();
      const {audio,attn} = status();
      if (audio.fx.sent === sent) continue;
      assert.equal(attn.id, id);
      assert.equal(audio.fx.sent, ++sent);
      heard.push([t, audio.fx.last.split('-')[0]]);
    }
    const expected = [...early,1440,...repeat];
    assert.equal(heard.length, expected.length, JSON.stringify({kind,heard}));
    for (const [i, [at, name]] of heard.entries()) {
      assert.equal(name, i === early.length ? 'ding' : 'knock');
      assert.ok(Math.abs(at - expected[i]) <= 40, JSON.stringify({kind,at,expected:expected[i]}));
    }
    start += 29000;
  }
});


// Watch the two blue pads in the firmware's own panel at rest and during
// actual taps. A desk strip or a frozen face could pass a state-only test.
test('both paws keep time through pokes and complaints, and settle for a tool wait', {skip}, async () => {
  const {c,step,clock,status}=await frozenBoard();
  const finger=c.cwrap('sim_input',null,['string']);
  function pad(x) {
    const frame=c._sim_frame(), heap=c.HEAPU8;
    // The pad shifts sideways with the gaze. Look for a run of gel
    // centred over this half of the keys. The flat resting pad has no rim.
    const gel=(x,y)=>{
      const p=frame+4*(502*y+x);
      return heap[p]===74 && heap[p+1]>=158 && heap[p+1]<=162 && heap[p+2]>=239 && heap[p+2]<=247;
    };
    for(let y=242;y<=288;y++) for(let left=x-33;left<x+8;left++) {
      if(!gel(left,y) || gel(left-1,y)) continue;
      let n=1;
      while(gel(left+n,y)) n++;
      const mid=left+Math.floor(n/2);
      if(n<17 || n>30 || Math.abs(mid-x)>21) continue;
      const top=frame+4*(502*(y-4)+mid), bottom=top+4*502*10;
      if(heap[top]===123 && heap[top+1]===199 && heap[bottom]===41 && heap[bottom+1]===125) return y;
      if(n<=21 && !gel(mid,y-1) && gel(mid-10,y+3) && gel(mid+10,y+3)) return y+6;
    }
  }
  for(const act of ['tool_use','analyzing','terminal','waiting']) {
    c._sim_power(0);
    c._sim_power(1); step(); step({t:'dbg.reset'}); clock(0);
    const send=mood=>step({...state,act,mood,vol:0,busy:1});
    send('focused');
    const windows=Array.from({length:3},()=>[[],[]]);
    for(let ms=0;ms<5920;ms+=40) {
      if([2000,3120,3800,4480].includes(ms)) finger('touch 160 116');
      if([2080,3200,3880,4560].includes(ms)) finger('release');
      clock(ms);
      if(ms===2200 || ms===3320) send('amused');
      if(ms===4680) send('grumpy');
      if(ms===2240 || ms===4720) {
        const snapshot=status();
        assert.equal(snapshot.base,'working');
        assert.equal(snapshot.act,act);
        assert.equal(snapshot.moment?.anim,ms===2240 ? 'poked' : 'tap_spam');
      }
      const stage=ms>=4560 ? 2 : ms>=2080 && ms<3120 ? 1 : ms>=640 && ms<2000 ? 0 : -1;
      if(stage<0) continue;
      for(const [i,x] of [211,290].entries()) windows[stage][i].push(pad(x));
    }
    for(const [stage,pair] of windows.entries()) for(const samples of pair) {
      const hits=samples.filter(Number.isFinite), message=act+' window '+stage+' '+hits.length+'/'+samples.length;
      assert.ok(hits.length>=samples.length*.9,message);
      const travel=Math.max(...hits)-Math.min(...hits);
      assert.ok(act==='waiting' ? travel<=1 : travel>=6,message+' travel '+travel);
    }
  }
  c._sim_power(0);
});

test('the pack can listen and return to the same silent reading desk', {skip}, async () => {
  const {step,clock,status} = await frozenBoard();
  const reading = {...state,act:'analyzing',mood:'focused',vol:0};
  step(reading);
  clock(1000);
  step({t:'do',id:1,name:'listening',play:'now',args:{}});
  for (const ms of [1350,8000,9600]) {
    clock(ms);
    if (ms===8000) step(reading);
    const snapshot=status();
    assert.equal(snapshot.base,'working');
    assert.equal(snapshot.act,'analyzing');
    assert.equal(snapshot.moment?.anim,'listening');
  }
  step({t:'do',id:2,name:'stop_listening',play:'now',args:{}});
  clock(10100);
  assert.equal(status().act,'analyzing');
  assert.notEqual(status().moment?.anim,'listening');
});
