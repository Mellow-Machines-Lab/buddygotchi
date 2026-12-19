// One display-only copy of the gel for a pinned worker. Reuse the staged
// firmware, but never attach a voice card, speaker, USB host or agent hook.
import { CANVAS, HEARTBEAT_MS } from './boop-simulator.js';
import { acts, chats } from './crew-motion.js';

export class FocusRig {
  command = 0;

  constructor(makeBoard, log) {
    this.makeBoard = makeBoard;
    this.log = log;
  }

  stop() {
    if (this.board?.on) this.board.power(false);
    this.listening = false;
    this.id = this.bounds = this.expression = this.pressed = this.line = null;
  }

  // The page's main board owns the cadence. A load that finishes after
  // leaving Focus cannot power on a desk or restore its previous owner.
  frame(row, mood, tier, busy, now, listening = false) {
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
    const face = this.expression;
    const reacting = face && now >= face.start && now < face.end;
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

  react(id, pet) {
    if (this.id !== id) return;
    // A short borrowed face after contact. Returning reads the latest
    // mood and act, including a change that arrived during the recoil.
    const mood = !pet.run ? 'pleased' : pet.run >= 3 ? 'grumpy' : 'amused';
    this.expression = {start:pet.at + 100, end:pet.at + 1367, mood};
    pet.live = true;
  }
}
