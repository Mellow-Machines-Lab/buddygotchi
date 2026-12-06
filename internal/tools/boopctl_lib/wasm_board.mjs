// A WebAssembly build of the board as a program that does what the native
// simulator's frozen build does on its stdin and stdout (simulator/core/
// main.cpp): each line the board's USB, a pass of its loop after each it
// handles, and what it says written out. So `boopctl mirror` plays the
// scenarios on it as it plays them on the simulator. Either build the Mac
// app carries: the Mac's mirror of the board (a character pack's
// mac/mirror/board.js, firmware/tools/mirror.sh) or the board on the
// screen, the simulator's core for a page (simulator/web/dist/boop-sim.js,
// simulator/web/build.sh), on a frozen clock here.
//
//   node internal/tools/boopctl_lib/wasm_board.mjs characters/boop/mac/mirror/board.js
//   node internal/tools/boopctl_lib/wasm_board.mjs simulator/web/dist/boop-sim.js
import {createRequire} from 'node:module';
import path from 'node:path';
import readline from 'node:readline';

const file = path.resolve(process.argv[2]);
// The simulator's core is a module, with its WebAssembly beside it; the mirror is one script.
const sim = path.basename(file) === 'boop-sim.js';
const core = await (sim ? (await import(file)).default : createRequire(import.meta.url)(file))();
const board = sim
  ? {
      power() {
        core.cwrap('sim_env', null, ['string', 'string'])('BOOP_SIM_FROZEN', '1');
        core._sim_power(1);
      },
      usb: core.cwrap('sim_usb', 'number', ['string']),
      tick: () => core._sim_tick(),
      said: () => core._sim_usb_out(),
    }
  : {
      power: () => core._mirror_power(),  // on a frozen clock, as the simulator's build starts
      usb: core.cwrap('mirror_send', 'number', ['string']),
      tick: () => core._mirror_tick(),
      said: () => core._mirror_said(),
    };
const said = () => {
  const at = board.said();
  if (at) process.stdout.write(core.UTF8ToString(at));
};
board.power();
for await (const line of readline.createInterface({input: process.stdin})) {
  const handled = board.usb(line + '\n');
  said();
  if (!handled) continue;
  board.tick();
  said();
}
