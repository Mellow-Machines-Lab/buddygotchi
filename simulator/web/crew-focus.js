// One display-only copy of the gel shared by all enlarged desks. Reuse the staged
// firmware, but never attach a voice card, speaker, USB host or agent hook.
import { CANVAS, HEARTBEAT_MS } from './boop-simulator.js';
import { acts, asks, chats, rests, winMs, wins } from './crew-motion.js';
import { subduedMood } from './crew.js';

// A resting face is authoritative. Only a neutral desk can pick up a
// subdued hint from a snapshot that arrives ahead of the board state.
function deskMood(mood, feelings, fallback = 'calm') {
  if (!mood || mood === 'calm') mood = subduedMood(mood,feelings) || fallback;
  return mood === 'cross' ? 'annoyed' : mood;
}

// One step down the pack's levels, with no escalation on repeated pokes.
// Changing the lasting mood itself is always up to the host.
const softer = {angry:'grumpy', grumpy:'annoyed', wounded:'sad', forlorn:'lonely'};

function touchFace(pet, previous, mood, feelings, random) {
  const age = previous ? Math.max(0,pet.at - previous.at) : 0;
  const pressure = (previous?.pressure ?? 0) * Math.exp(-age / 1800);
  pet.pressure = pet.run ? Math.min(5,pressure + 1) : pressure * .2;
  if (!['calm','happy','focused'].includes(mood))
    return !pet.run && Object.hasOwn(softer,mood) ? softer[mood] : mood;

  const {happy=0, proud=0, focused=0, cross=0, lonely=0, company=0,
    playful=0, tired=0, tense=0, temperament} = feelings;
  const gentle = temperament === 'gentle', cheeky = temperament === 'cheeky';
  const edge = temperament === 'grumpy' ? 1.25 : temperament === 'provocative' ? .65 : 0;
  const warmth = happy + .5*proud + company + lonely + 1.5*gentle + (mood === 'happy');
  const play = playful + .65*cheeky + .5*(temperament === 'provocative');
  const stress = cross + .4*(tired + tense) + edge;
  const friction = stress + pressure * (.95 - .35*gentle);
  let weights;
  if (mood === 'focused') {
    weights = {focused:2 + focused, curious:pet.run ? 4 : 6, determined:1 + (pet.run ? friction : focused)};
  } else if (mood === 'happy') {
    weights = {happy:2 + happy, pleased:1 + 2*warmth, amused:3 + 2*play, mischievous:1 + 3*play};
    if (!pet.run) weights.affectionate = 3 + 4*warmth;
  } else if (!pet.run) {
    weights = {
      pleased: 4 + tired + stress, affectionate: 3 + 4*warmth, happy: 2 + happy,
      amused: 1 + 2*play, curious: 1 + focused, mischievous: 2*play,
    };
  } else {
    weights = {
      curious: 4 + focused + .5*tense, surprised: 2 + tense,
      annoyed: 1 + 4*friction, grumpy: 2*friction**2,
      angry: 3*Math.max(0,pressure - 2)**2,
      amused:3 + 2*play, mischievous:1 + 3*play, pleased:1 + 2*warmth,
    };
  }
  delete weights[previous?.face];
  if (!previous?.face) delete weights[mood];
  let draw = random() * Object.values(weights).reduce((sum,n) => sum+n,0);
  for (const [face,weight] of Object.entries(weights)) if ((draw -= weight) < 0) return face;
}

export class FocusRig {
  command = 0;

  constructor(makeBoard, log, random = Math.random) {
    this.makeBoard = makeBoard;
    this.log = log;
    this.random = random;
  }

  prepare() {
    return this.loading ??= this.makeBoard().then(board => {
      this.board = board;
    }).catch(() => {
      this.failed = true;
      this.log('Live desk unavailable. Using the main board.');
    });
  }

  stop() {
    if (this.board?.on) this.board.power(false);
    this.listening = false;
    this.id = this.scene = this.bounds = this.expression = this.pressed = this.line = this.clipMood = null;
  }

  // Only the primary board owns real requests, sound, the microphone or the link.
  frame(row, mood, tier, busy, now, listening = false, feelings, reduced = false, previewHead = false) {
    if (!row || this.failed) { this.stop(); return; }
    if (!this.board) { this.prepare(); return; }
    const age = Math.max(0, now - row.since);
    const working = row.status === 'working', waiting = row.status === 'waiting';
    const kind = Object.hasOwn(asks,row.kind) ? row.kind : 'approve';
    const win = row.status === 'done' && !reduced && age < winMs(row);
    const fail = row.status === 'failed' && !reduced && age < 2500;
    const rest = row.status === 'done' && !win && !reduced && rests.includes(row.rest) ? row.rest : null;
    const knock = waiting && previewHead && !reduced && !listening;
    // A finish Moment can outlive its sign. Retire that isolated scene
    // before returning to work. A rename or work activity change stays warm.
    const scene = working ? 'work' : waiting ? [kind,row.request,knock].join('/') :
      [row.status,row.since,win,fail,rest].join('/');
    if (this.id !== row.id || this.scene !== scene || this.reduced !== reduced) this.stop();
    const start = this.id == null;
    if (start) {
      this.id = row.id;
      this.scene = scene;
      this.reduced = reduced;
      this.started = now;
      this.board.power(true,{manual:true});
    }
    // A neutral host leaves the expression to the scene. A touch during
    // a failure or a win then follows the face already on that desk.
    this.defaultMood = waiting ? ({approve:'calm',question:'curious',plan:'focused'})[kind] :
      row.status === 'failed' ? 'sad' : row.status === 'done' ? rest === 'idle-proud' ? 'proud' : 'happy' : 'calm';
    const owner = deskMood(mood,feelings,this.defaultMood);
    if (this.expression && (listening || now >= this.expression.end || this.expression.owner !== owner))
      this.expression = null;
    const face = this.expression;
    const reacting = face && now >= face.start;
    const act = acts.includes(row.act) || chats.includes(row.act) ? row.act : 'tool_use';
    const state = {t:'state', base:working || knock ? 'working' : 'idle', vol:0,
      busy:working || knock ? Math.max(1,busy) : 0, mood:reacting ? face.mood : owner,
      when:working && tier ? ['day',tier] : ['day']};
    if (working) state.act = act;
    if (knock) state.attn = {agent:'codex',kind,project:'',id:1,more:0};
    const line = JSON.stringify(state);
    const changed = line !== this.line || listening !== !!this.listening;
    // Reduce Motion holds a full-resolution pose. No ticking board or
    // retained mutable frame from a different desk behind it.
    if (reduced && !changed) return this.board.frame;
    if (line !== this.line || now - this.sent >= HEARTBEAT_MS) {
      this.board.send(line);
      this.line = line;
      this.sent = now;
    }
    const play = (name,args) => this.board.send(JSON.stringify({t:'do', id:++this.command, play:'now',name,args}));
    const resumed = this.listening && !listening;
    if (listening !== !!this.listening) {
      this.listening = listening;
      play(listening ? 'listening' : 'stop_listening',{});
    }
    // Gel deals its own wins. Read that choice once on the isolated
    // display so the thumbnail and Done sign follow the same timing.
    if (start && !listening && (win || fail)) {
      // Inherit the state's face so a later mood update can reach the
      // ongoing celebration without restarting its clock or drawing twice.
      play('task_complete',{outcome:win ? 'success' : 'failure',loops:1});
    } else if (!listening) {
      const clip = waiting && !knock ? asks[kind] : rest !== 'tea' && rest;
      // A named clip requires an explicit face. Replace just that borrowed
      // face when the state changes, without replaying the body gesture.
      if (clip && (start || resumed || this.clipMood !== state.mood)) {
        play('react',{clip:start || resumed ? clip : undefined,mood:state.mood});
        this.clipMood = state.mood;
      }
    }
    // Draw after the state, before returning to the compositor. For a
    // fresh result use its elapsed time, even if it started off screen.
    this.board.drawNow();
    if (start && win && !listening && this.board.addEventListener) {
      const read = e => {
        const msg = JSON.parse(e.detail);
        const index = msg.moment?.variant - 1;
        if (msg.t === 'dbg.state' && wins[index]) row.win = index;
      };
      this.board.addEventListener('line',read);
      this.board.send('{"t":"dbg.state"}');
      this.board.drawNow();
      this.board.removeEventListener('line',read);
    }
    if (reduced || (start && (win || fail || knock))) {
      const ms = reduced ? 1000 : Math.min(30000,Math.floor(age));
      if (ms) {
        this.board.send(JSON.stringify({t:'dbg.clock',step:ms}));
        this.board.drawNow();
        if (!reduced) {
          this.board.send('{"t":"dbg.clock","run":true}');
          this.board.drawNow();
        }
      }
    }
    return this.board.frame;
  }

  // Invert CrewWindow.paintLive's centred 502 × 324 crop, then convert
  // from panel pixels to the simulator's logical touch coordinates.
  point({cx,bottom,scale}, x, y) {
    const px = 251 + (x - cx) / scale, py = 328 + (y - bottom) / scale;
    const coord = (v, size, limit) => Math.max(0, Math.min(limit-1, Math.round(v * limit / size)));
    return [coord(px,502,CANVAS[0]), coord(py,410,CANVAS[1])];
  }

  touch(press, x, y) {
    if (press.body !== this.id || !this.bounds) return;
    this.board.touch(...this.point(this.bounds, x, y));
    this.pressed = press;
  }

  release(press) {
    if (press && this.pressed === press) {
      this.board.release();
      this.pressed = null;
    }
  }

  reacting(now) {
    return !!this.pressed || now < this.expression?.end;
  }

  react(id, pet, previous, mood, feelings = {}) {
    if (this.id !== id || this.listening || this.reduced) return;
    // Roll once on release. Return to the latest act and mood, never
    // flashing the old face between two taps in the same burst.
    const owner = deskMood(mood,feelings,this.defaultMood);
    pet.face = touchFace(pet,previous,owner,feelings,this.random);
    this.expression = {start:pet.at + (this.reacting(pet.at) ? 0 : 100),
      end:pet.at + 1367, mood:pet.face, owner};
    pet.live = true;
  }
}
