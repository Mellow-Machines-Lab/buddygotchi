import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createRequire } from 'node:module';
import { AgendaSign, notificationBank } from '../web/crew-agenda.js';

const { render } = createRequire(import.meta.url)('../../characters/boop/design/slime-blob/sound/sfx.js');
const meeting = { token:31, kind:'meeting', heading:'09:30 · Meeting soon', detail:'Product review' };
const audio = {
  createBuffer(channels,length,rate) {
    assert.equal(channels,1);
    assert.equal(rate,22050);
    const samples = new Float32Array(length);
    return {getChannelData:() => samples};
  },
};

function setup(card=meeting) {
  const crew = {agendaAllowed:true, agendaVolume:6, backlight:255, reduced:{matches:false}, live:{}, moments:new Map()};
  const messages = [], calls = [];
  const sign = new AgendaSign(crew, msg=>messages.push(msg), (name,options)=>{
    calls.push(name);
    return render(name,options);
  });
  const canvas = {
    save(){}, restore(){}, beginPath(){}, roundRect(){}, clip(){}, stroke(){}, fill(){}, rotate(){},
    closePath(){}, arc(){}, moveTo(){}, lineTo(){}, quadraticCurveTo(){}, translate(){},
    measureText: s => ({width:Array.from(s).length * 17}),
    fillText: text => canvas.words.push(text),
  };
  sign.offer(card,0);
  function draw(now) {
    canvas.words = [];
    sign.draw(canvas,now);
    return canvas.words;
  }
  function sound(now, speaker=audio) {
    return sign.buffer(now,speaker,512,22050)?.getChannelData(0) ?? null;
  }
  return {sign, crew, messages, calls, draw, sound};
}

test('one offer survives host ticks, updates in place and returns only a token', () => {
  const {sign, messages, draw, sound} = setup();
  draw(0);
  assert.ok(sound(10));
  draw(900);
  sign.offer({...meeting,detail:'新产品评审'},1000);
  assert.equal(draw(1000)[1],'新产品评审');
  assert.deepEqual(messages,[]);
  assert.equal(sound(1000),null);
  draw(1110);
  sign.offer(meeting,2000);
  draw(2200);
  assert.deepEqual(messages,[{agendaSeen:31}]);
  assert.equal(sign.touch(251,170,2200),false);
  assert.equal(sign.touch(251,42,2200),true);
  sign.offer(meeting,2300);
  assert.deepEqual(draw(2350),[]);
  assert.equal(sign.touch(251,42,2350),false);
  assert.deepEqual(messages,[{agendaSeen:31},{agendaOpen:31}]);
});

test('no personal detail during a greeting, request, conversation or quiet time', () => {
  const {crew, messages, draw, sign, sound} = setup();
  crew.moments.set(1,{greeting:true});
  sign.offer(null);
  draw(0);
  crew.moments.clear();
  sign.offer(meeting,30);
  assert.deepEqual(draw(980),[]);
  crew.moments.set(2,{call:true});
  assert.ok(draw(1010).length);
  assert.ok(sound(1010));
  crew.attention = 6;
  assert.equal(sound(1020),null);
  assert.deepEqual(draw(1030),[]);
  crew.attention = null;
  assert.ok(draw(1040).length);
  assert.equal(sound(1040),null);
  crew.moments.set(3,{call:false});
  assert.deepEqual(draw(1050),[]);
  crew.moments.clear();
  for (const gate of ['agendaAllowed','backlight','demo','previewID','listening','replyUntil',
                     'suspended','quietMotion','presenting','faceDown']) {
    const previous = crew[gate];
    crew[gate] = previous ? false : 3000;
    assert.deepEqual(draw(1100),[],gate);
    crew[gate] = previous;
  }
  crew.live.head = 7;
  assert.deepEqual(draw(1200),[]);
  assert.deepEqual(messages,[]);
});

test('withdrawal and lost heartbeat clear the sign, hit target and remaining audio', () => {
  const {draw, sign, sound, messages} = setup();
  draw(0);
  assert.ok(sound(0));
  sign.offer(null,25);
  assert.equal(sound(30),null);
  assert.deepEqual(draw(40),[]);
  sign.offer({...meeting,token:32},1000);
  draw(1000);
  draw(1300);
  assert.deepEqual(draw(4001),[]);
  assert.equal(sign.touch(251,42,4002),false);
  assert.deepEqual(messages,[]);
  sign.offer({...meeting,token:33},5000);
  draw(5000);
  sign.reset();
  assert.deepEqual(draw(5030),[]);
  assert.equal(sound(5030),null);
});

test('each gesture gets at most one brief gel sound, none for the briefing', () => {
  const {sign, draw, sound, calls, crew} = setup();
  let now = 0;
  for (const kind of ['meeting','reminder','invitation','cancelled','briefing']) {
    sign.offer({...meeting,kind,token:now+1},now);
    assert.ok(draw(now).length);
    const samples = sound(now);
    if (kind === 'briefing') assert.equal(samples,null);
    else assert.ok(samples.some(n=>n!==0) && samples.every(n=>Math.abs(n)<.25));
    now += 24;
  }
  assert.deepEqual(calls,['peek','pip','reach','nod']);
  for (const muted of [true,false]) {
    crew.agendaVolume = muted ? 0 : 10;
    sign.offer({...meeting,token:now+1},now);
    draw(now);
    assert.equal(sound(now,muted ? audio : null),null);
    crew.agendaVolume = 10;
    assert.equal(sound(now+24),null);
    now += 48;
  }
  draw(now);
  sign.offer({...meeting,token:500},now);
  draw(now);
  assert.ok(sound(now));
  assert.equal(sound(now+24,null),null);
  assert.equal(sound(now+48),null);
});

test('a speaking worker keeps the speaker and a changed token drops the old tail', () => {
  const {crew, draw, sign, sound, calls} = setup();
  crew.voices = {playing:[{}]};
  draw(0);
  assert.equal(sound(10),null);
  crew.voices.playing = [];
  assert.equal(sound(30),null);
  sign.offer({...meeting,token:32},50);
  draw(50);
  assert.ok(sound(55));
  sign.offer({...meeting,token:33,kind:'briefing'},70);
  draw(70);
  assert.equal(sound(80),null);
  assert.deepEqual(calls,['peek']);
});

test('a static sign respects composed names and can open before the receipt', () => {
  const detail = '新产品评审 · 한국어 · 日本語 · 👩🏼‍💻'.repeat(3);
  const {crew, draw, sign, messages} = setup({...meeting,detail});
  crew.reduced.matches = true;
  const labels = draw(0);
  assert.equal(labels[1],'新产品评审 · 한국어 · 日本…');
  assert.ok(sign.touch(251,42,0));
  assert.deepEqual(messages,[{agendaOpen:31}]);
  assert.deepEqual(draw(1500),[]);
});

const mail = {...meeting,kind:'mail',heading:'Mail',detail:'New message',voice:'mail.plain'};
const spoken = {id:'mail.plain',kind:'mail',offset:0,length:11025,explicit:false};
const strong = {...spoken,id:'mail.explicit',explicit:true,offset:11025};
const bytes = new Uint8Array(22050).fill(192,0,11025).fill(64,11025).buffer;

test('notification bank requires scoped IDs and non-overlapping, bounded PCM', () => {
  assert.equal(notificationBank([strong,spoken],bytes).get('mail.plain').pcm[0],192);
  for (const change of [{offset:-1},{length:0},{length:11026},{length:1.2},{id:'mail.plain'},
                        {kind:'meeting'},{kind:'prototype'},{id:'../mail'},{explicit:1}])
    assert.throws(()=>notificationBank([spoken,{...strong,...change}],bytes));
  assert.throws(()=>notificationBank([spoken,{...strong,offset:11024}],bytes));
});

test('all six signs can play one line after the accent, with fades and no replay', () => {
  for (const kind of ['meeting','reminder','invitation','cancelled','briefing','mail']) {
    const card = {...mail,kind,voice:kind+'.plain'};
    const {sign, draw, sound, messages, calls} = setup(card);
    sign.voices = notificationBank([{...spoken,kind,id:card.voice}],bytes);
    draw(0);
    const output = [];
    for (let n=0;n<65;n++) {
      const now = n*512*1000/22050;
      if (n===43) sign.offer(card,now);
      draw(now);
      output.push(...(sound(now) ?? []));
    }
    const prefix = kind === 'briefing' ? 0 :
      render(calls[0],{sampleRate:22050}).data.length + Math.round(.09*22050);
    if (prefix) {
      assert.ok(output.slice(0,prefix-2000).some(v=>v!==0));
      assert.ok(output.slice(prefix-1800,prefix).every(v=>v===0));
    } else assert.deepEqual(calls,[]);
    assert.equal(output[prefix],0);
    assert.ok(output[prefix+4]>0 && output[prefix+4]<.24);
    assert.ok(Math.abs(output[prefix+10000]-.24)<.001);
    assert.ok(output[prefix+22045]>0 && output[prefix+22045]<.24);
    assert.ok(output.slice(prefix+22049).every(v=>v===0));
    assert.deepEqual(messages,[{agendaSeen:31}]);
    assert.equal(sound(1520),null);
  }
});

test('only an explicit mail opt-in can play its take; a title is never a route', () => {
  const bank = notificationBank([spoken,strong],bytes);
  for (const patch of [{},{explicit:false},{explicit:'true'},{kind:'invitation',explicit:true},
                        {voice:'missing'},{voice:undefined,detail:strong.id},{explicit:true}]) {
    const {draw, sound, sign} = setup({...mail,voice:strong.id,...patch});
    sign.voices = bank;
    draw(0);
    let last;
    for (let n=0;n<22;n++) last=sound(n*23);
    if (patch.explicit === true && patch.kind == null) assert.ok(last.every(v=>v<0));
    else assert.equal(last,null);
  }
});

test('a revoked opt-in, mute, pause or urgent interaction cannot resume a partial word', () => {
  for (const reason of ['revoke','mute','voice','microphone','attention','foreground','pause','touch','replace','expiry']) {
    const card = {...mail,voice:strong.id,explicit:true};
    const {crew,draw,sign,sound} = setup(card);
    sign.voices = notificationBank([spoken,strong],bytes);
    draw(0);
    for (let n=0;n<22;n++) assert.ok(sound(n*23));
    if (reason==='revoke') sign.offer({...card,explicit:false},510);
    if (reason==='mute') crew.agendaVolume = 0;
    if (reason==='voice') crew.voices = {playing:[{}]};
    if (reason==='microphone') crew.listening = true;
    if (reason==='attention') crew.live.head = 3;
    if (reason==='touch') { draw(510); assert.ok(sign.touch(251,42,510)); }
    if (reason==='replace') sign.offer({...mail,token:32},510);
    const now = reason==='pause' ? 850 : reason==='expiry' ? 3200 : 510;
    assert.equal(sound(now,reason==='foreground' ? null : audio),null,reason);
    crew.agendaVolume=6; crew.voices=null; crew.listening=false; crew.live.head=null;
    if (reason==='revoke') sign.offer(card,now+2);
    assert.equal(sound(now+24),null,reason);
  }
});
