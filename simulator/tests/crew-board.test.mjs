// Drive the same firmware as the Mac window, without a speaker or a live
// agent. Build the web simulator first, or point BOOP_CREW_DIST at a trial.
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { CrewWindow, Desks } from '../web/crew.js';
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

test('react plays a recorded hello and one timed accent for each greeting or acknowledgement', {skip}, async () => {
  const {c, step, clock, status} = await frozenBoard();
  const voice = readFileSync(join(boop, 'voice/voice.bin'));
  const at = c._sim_card(voice.length);
  c.HEAPU8.set(voice, at);
  c.cwrap('sim_input', null, ['string'])('card in');
  clock(200);
  assert.notEqual(step({t:'hello'}).voice, 'none');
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

test('one audible knock sequence per head, including one climb then a silent hold', {skip}, async () => {
  const {c, step, clock, status} = await frozenBoard();
  const ask = (id, kind) => ({...state, attn:{agent:'claude',project:'Build',kind,id,more:id === 21 ? 1 : 0}});
  const heard = [];
  let sent = 0;
  for (let t = 20; t <= 33000; t += 20) {
    clock(t);
    if ([1000,10000,20000].includes(t)) step(ask(21,'question'));
    if (t === 30000) step(ask(24,'plan'));
    c._sim_sound();
    const {audio,attn} = status();
    if (audio.fx.sent === sent) continue;
    assert.equal(audio.fx.sent, ++sent);
    heard.push([attn.id, t, audio.fx.last.split('-')[0]]);
  }
  const hits = name => json(join(clips, name + '.json')).cues
    .filter(([,cue]) => cue === 'screen_knock').map(([ms]) => ms);
  const opening = hits('knock');
  const late = hits('knock-climb').map(ms => climbAt + ms);
  for (const [id, start, expected] of [[21,1000,[...opening,...late]], [24,30000,opening]]) {
    const cues = heard.filter(([owner]) => owner === id);
    const knocks = cues.filter(([, ,name]) => name === 'knock');
    assert.equal(knocks.length, expected.length);
    knocks.forEach(([,at],i) => assert.ok(Math.abs(at - start - expected[i]) <= 40));
    assert.equal(cues.length, expected.length + 1);
    assert.equal(cues[opening.length][2], 'ding');
  }
  assert.equal(heard.length, 2 * (opening.length + 1) + late.length);
});
