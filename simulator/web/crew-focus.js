// One display-only copy of the gel for a pinned worker. Reuse the staged
// firmware, but never attach a voice card, speaker, USB host or agent hook.
import { CANVAS, HEARTBEAT_MS } from './boop-simulator.js';
import { acts, chats } from './crew-motion.js';
import { subduedMood } from './crew.js';

// These are existing pack moods. A stroke can calm a busy worker, whereas
// a quick series of pokes earns increasingly impatient looks. No timers
// between gestures: each desk carries its own decaying touch history.
function touchFace(pet, previous, mood, feelings, random) {
  const {happy=0, proud=0, focused=0, cross=0, lonely=0, company=0,
    playful=0, tired=0, tense=0, temperament} = feelings;
  const gentle = temperament === 'gentle', cheeky = temperament === 'cheeky';
  const edge = temperament === 'grumpy' ? 1.25 : temperament === 'provocative' ? .65 : 0;
  const warmth = happy + .5*proud + company + lonely + 1.5*gentle +
    Number(['happy','affectionate','lonely','forlorn'].includes(mood));
  const play = playful + .65*cheeky + .5*(temperament === 'provocative') +
    Number(['amused','mischievous','excited'].includes(mood));
  const low = subduedMood(mood,feelings);
  const stress = cross + .4*(tired + tense) + edge + (low === 'cross');
  const age = previous ? Math.max(0,pet.at - previous.at) : 0;
  const pressure = (previous?.pressure ?? 0) * Math.exp(-age / 1800);
  pet.pressure = pet.run ? Math.min(5,pressure + 1) : pressure * .2;
  const friction = stress + pressure * (.95 - .35*gentle);
  let weights;
  if (!pet.run) {
    weights = low ? {calm:6, curious:1, affectionate:low === 'sad' ? 1 + warmth : 0} : {
      pleased: 4 + tired + stress, affectionate: 3 + 4*warmth, happy: 2 + happy,
      amused: 1 + 2*play, curious: 1 + focused, mischievous: 2*play,
    };
  } else if (low === 'sad') {
    weights = {calm:5, curious:3, surprised:1};
  } else {
    weights = {
      curious: 4 + focused + .5*tense + (mood === 'focused'), surprised: 2 + tense,
      annoyed: 1 + 4*friction, grumpy: 2*friction**2,
      angry: 3*Math.max(0,pressure - 2)**2,
    };
    if (!low) Object.assign(weights, {amused:3 + 2*play, mischievous:1 + 3*play, pleased:1 + 2*warmth});
  }
  delete weights[previous?.face];
  if (Object.keys(weights).some(key => key !== mood && weights[key] > 0)) delete weights[mood];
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

  stop() {
    if (this.board?.on) this.board.power(false);
    this.listening = false;
    this.id = this.bounds = this.expression = this.pressed = this.line = null;
  }

  // The page's main board owns the cadence. A load that finishes after
  // leaving Focus cannot power on a desk or restore its previous owner.
  frame(row, mood, tier, busy, now, listening = false, feelings) {
    if (row?.id !== this.id && this.id != null) this.stop();
    if (!row || this.failed) return;
    if (!this.board) {
      this.loading ??= this.makeBoard().then(board => {
        this.board = board;
        board.pace = 33;
        board.awake = true;
      }).catch(() => {
        this.failed = true;
        this.log('Live Focus unavailable. Keeping the recorded desk.');
      });
      return;
    }
    if (this.id == null) {
      this.id = row.id;
      this.board.power(true);
      this.started = now;
    }
    // A new upset can arrive while a playful look is still in flight.
    const low = this.expression && subduedMood(mood,feelings);
    if (listening || now >= this.expression?.end ||
        (low && low !== this.expression.low && !['calm','curious','surprised'].includes(this.expression.mood)))
      this.expression = null;
    const face = this.expression;
    const reacting = face && now >= face.start;
    const act = acts.includes(row.act) || chats.includes(row.act) ? row.act : 'tool_use';
    const line = JSON.stringify({t:'state', base:'working', act, busy:Math.max(1,busy), vol:0,
      mood:reacting ? face.mood : (mood || 'calm'), when:tier ? ['day',tier] : ['day']});
    if (line !== this.line || now - this.sent >= HEARTBEAT_MS) {
      this.board.send(line);
      this.line = line;
      this.sent = now;
    }
    // Borrow the pack's listening expression on this same working body.
    // Only the main board receives BOOT or talks to the microphone host.
    if (listening !== !!this.listening) {
      this.listening = listening;
      this.board.send(JSON.stringify({t:'do', id:++this.command, play:'now',
        name:listening ? 'listening' : 'stop_listening', args:{}}));
    }
    // Skip the power-on frame. Keep the current desk through startup.
    if (now - this.started < 100 || !this.board.frame) return;
    return this.board.frame;
  }

  // Invert CrewWindow.paintLive's centred 502 × 324 crop, then convert
  // from panel pixels to the simulator's logical touch coordinates.
  touch(press, x, y) {
    if (press.body !== this.id || !this.bounds) return;
    const {cx,bottom,scale} = this.bounds;
    const px = 251 + (x - cx) / scale, py = 328 + (y - bottom) / scale;
    const coord = (v, size, limit) => Math.max(0, Math.min(limit-1, Math.round(v * limit / size)));
    this.board.touch(coord(px,502,CANVAS[0]), coord(py,410,CANVAS[1]));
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
    if (this.id !== id || this.listening) return;
    // Roll once on release. Return to the latest act and mood, never
    // flashing the old face between two taps in the same burst.
    pet.face = touchFace(pet,previous,mood,feelings,this.random);
    this.expression = {start:pet.at + (this.reacting(pet.at) ? 0 : 100),
      end:pet.at + 1367, mood:pet.face, low:subduedMood(mood,feelings)};
    pet.live = true;
  }
}
