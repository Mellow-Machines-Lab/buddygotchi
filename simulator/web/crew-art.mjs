// Capture Boop's desk poses from the firmware built beside the page.
//   node simulator/web/crew-art.mjs [dist]
// One RGB atlas lets the window show many desks with one running board.
import { writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { deflateSync } from 'node:zlib';

const dist = process.argv[2] ? resolve(process.argv[2]) : fileURLToPath(new URL('./dist/', import.meta.url));
const { default: make } = await import(pathToFileURL(join(dist, 'boop-sim.js')));
const desk = { t: 'state', base: 'working', act: 'working', mood: 'calm', busy: 1, when: ['day'], vol: 0 };
// Take the computer away as soon as the turn succeeds. Keep the same gel
// for the hop and the quiet pose with a cup.
const happy = { t: 'state', base: 'idle', mood: 'happy', vol: 0 };
const ask = { ...desk, attn: { agent: 'claude', project: 'desk', kind: 'approve', more: 0, id: 21 } };
const finish = (outcome, mood) => ({ t: 'do', id: 1, name: 'task_complete', args: { outcome, loops: 1, mood } });

// First frame, frame count, period and start (ms since the event).
// The knock's contacts at 900 and 1200 ms land on frames 39 and 44.
const takes = [
  { first: 0, count: 32, period: 80, start: 0, state: { ...desk, when: ['day', 'typing'] } },
  { first: 32, count: 20, period: 60, start: 480, event: ask },
  { first: 52, count: 12, period: 80, start: 540, state: happy, event: finish('success', 'happy') },
  { first: 64, count: 1, start: 1100, event: finish('failure', 'sad') },
  { first: 65, count: 1, start: 0 },
  { first: 66, count: 1, start: 0, state: happy },
];
const columns = 8, w = 220, h = 134;
const frames = takes.at(-1).first + takes.at(-1).count;
const width = columns * w, height = Math.ceil(frames / columns) * h;
const stride = width * 3 + 1; // filter byte, then RGB
const pixels = Buffer.alloc(height * stride);

function capture(core, index, knocking) {
  const panel = core._sim_width(), image = core._sim_frame();
  if (!image || panel !== 502 || core._sim_height() !== 410) throw Error('Expected a 502 × 410 Boop frame');
  const src = core.HEAPU8, row = panel * 4;
  const at = Math.floor(index / columns) * h * stride + index % columns * w * 3 + 1;
  // Follow the top of the hop so the smile's apex stays in the crop.
  const top = index >= 54 && index <= 57 ? 30 : 44;
  // Average 2 × 2 pixels in the 440 × 268 desk. Leave the strip and
  // needs-you band out. The crew has one shared strip and band.
  for (let y = knocking ? 25 : 0; y < h; y++) {
    let dst = at + y * stride;
    let p = image + (top + 2 * y) * row + 30 * 4;
    for (let x = 0; x < w; x++, p += 8) {
      for (let c = p; c < p + 3; c++) {
        pixels[dst++] = (src[c] + src[c + 4] + src[c + row] + src[c + row + 4] + 2) >> 2;
      }
    }
  }
}

for (const { first, count, period = 20, start, state = desk, event } of takes) {
  const core = await make();
  core.cwrap('sim_env', null, ['string', 'string'])('BOOP_SIM_FROZEN', '1');
  const usb = core.cwrap('sim_usb', null, ['string']);
  function step(input) {
    if (input) usb(JSON.stringify(input) + '\n');
    core._sim_tick();
    const line = core._sim_usb_out();
    if (line && core.UTF8ToString(line).includes('"error"')) throw Error(core.UTF8ToString(line));
  }
  core._sim_power(1);
  step();
  step({ t: 'dbg.reset' });
  step({ t: 'dbg.clock', freeze: 0 });
  step(state);
  // One second at the desk before the event, as in the knock scenario.
  for (let t = 20; t <= 1000 + start + (count - 1) * period; t += 20) {
    step({ t: 'dbg.clock', freeze: t });
    if (t === 1000 && event) step(event);
    const elapsed = t - 1000 - start;
    if (elapsed >= 0 && elapsed % period === 0) capture(core, first + elapsed / period, event === ask);
  }
  core._sim_power(0);
}

// PNG with the Sub filter. Keep the simulator build free of npm dependencies.
for (let y = 0; y < height; y++) {
  const offset = y * stride;
  pixels[offset] = 1;
  for (let p = offset + stride - 1; p > offset + 3; p--) pixels[p] -= pixels[p - 3];
}
function u32(value) {
  const b = Buffer.alloc(4);
  b.writeUInt32BE(value >>> 0);
  return b;
}
function chunk(kind, ...data) {
  const bytes = Buffer.concat([Buffer.from(kind), ...data]);
  let crc = -1;
  for (const byte of bytes) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return Buffer.concat([u32(bytes.length - 4), bytes, u32(~crc)]);
}
writeFileSync(join(dist, 'crew.png'), Buffer.concat([
  Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
  chunk('IHDR', u32(width), u32(height), Buffer.from([8, 2, 0, 0, 0])),
  chunk('IDAT', deflateSync(pixels)),
  chunk('IEND'),
]));
