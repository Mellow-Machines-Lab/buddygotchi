// A WebAssembly build of the board as a program that does what the native
// simulator's frozen build does on its stdin and stdout (simulator/core/
// main.cpp): each line the board's USB, a pass of its loop after each it
// handles, and what it says written out. So `boopctl mirror` plays the
// scenarios on it as it plays them on the simulator. The build is the one
// the Mac app carries, the simulator's core for a page
// (simulator/web/dist/boop-sim.js, simulator/web/build.sh), on a frozen
// clock here.
//
//   node internal/tools/boopctl_lib/wasm_board.mjs simulator/web/dist/boop-sim.js
import path from 'node:path';
import readline from 'node:readline';

const core = await (await import(path.resolve(process.argv[2]))).default();
const usb = core.cwrap('sim_usb', 'number', ['string']);
const said = () => {
  const at = core._sim_usb_out();
  if (at) process.stdout.write(core.UTF8ToString(at));
};
core.cwrap('sim_env', null, ['string', 'string'])('BOOP_SIM_FROZEN', '1');
core._sim_power(1);
for await (const line of readline.createInterface({input: process.stdin})) {
  const handled = usb(line + '\n');
  said();
  if (!handled) continue;
  core._sim_tick();
  said();
}
