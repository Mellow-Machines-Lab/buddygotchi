// Record the actual staged firmware in the same order the Mac window uses.
//   node simulator/web/crew-art.mjs [dist]
import { readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { deflateSync } from 'node:zlib';
import { strict as assert } from 'node:assert';
import { cell, acts, chats, tiers, asks, workStrips, stills, openings, reminders, climbAt, holds, wins, breaks, touches } from './crew-motion.js';
import { gestureNames, knockClimbAtMs, recipe } from '../../characters/boop/tools/slimegen/scenes.mjs';

const dist = process.argv[2] ? resolve(process.argv[2]) : fileURLToPath(new URL('./dist/', import.meta.url));
const { default: make } = await import(pathToFileURL(join(dist, 'boop-sim.js')));
const pack = name => JSON.parse(readFileSync(new URL('../../characters/boop/' + name + '.json', import.meta.url)));
const clip = name => pack('rig/clips/' + name);
const faces = [...new Set(pack('character').lasting.flatMap(m => m.levels ?? m.id))];
const desk = { t: 'state', base: 'working', busy: 1, when: ['day'], mood: 'calm', vol: 0 };
const idle = mood => ({ t: 'state', base: 'idle', mood, vol: 0 });
const ask = { ...desk, attn: { agent: 'claude', project: 'desk', kind: 'approve', more: 0, id: 21 } };
const finish = (id, outcome, mood) => ({ t: 'do', id, name: 'task_complete', args: { outcome, loops: 1, mood } });

const { columns, width: w, height: h } = cell;
const width = columns * w, stride = width * 3;
let pixels, height, filled;
function sheet(last) {
  const count = last.first + last.count;
  height = Math.ceil(count / columns) * h;
  assert.ok(width <= 4096 && height <= 4096);
  pixels = Buffer.alloc(height * stride);
  filled = new Uint8Array(count);
}

const core = await make();
core.cwrap('sim_env', null, ['string', 'string'])('BOOP_SIM_FROZEN', '1');
const usb = core.cwrap('sim_usb', null, ['string']);
function step(input) {
  if (input) usb(JSON.stringify(input) + '\n');
  core._sim_tick();
  const line = core._sim_usb_out();
  if (!line) return;
  const replies = core.UTF8ToString(line).trim().split('\n').map(s => JSON.parse(s));
  for (const r of replies) if (r.t === 'error' || r.ok === false) throw Error(JSON.stringify({input, r}));
  return replies.find(r => r.t === input?.t);
}
const clock = freeze => step({ t: 'dbg.clock', freeze });
const status = () => step({ t: 'dbg.state' });
function start(state) {
  core._sim_power(1);
  step();
  step({ t: 'dbg.reset' });
  clock(0);
  step(state);
  assert.equal(status().mood, state.mood);
}

// Sample a centred crop above the strip. Keep both palms in the climb,
// leaving out the board's full-width amber banner and the Mac footer.
function capture(index, full = false, alert = false) {
  const at = core._sim_frame(), source = core.HEAPU8;
  assert.ok(at && core._sim_width() === 502 && core._sim_height() === 410);
  // Allow for leaning past the laptop. The full stage is a few pixels
  // wider than the screen, so pad the sides instead of reading the next row.
  const scale = full ? 3 : 2.7, left = 251 - w * scale / 2, top = full ? 4 : 22;
  const dest = Math.floor(index / columns) * h * stride + (index % columns) * w * 3;
  for (let y = 0; y < h; y++) {
    const sy = Math.round(top + scale * y);
    if (alert && sy < 92) continue;
    let out = dest + y * stride;
    for (let x = 0; x < w; x++) {
      const sx = Math.round(left + scale * x);
      if (sx < 0 || sx + 2 >= 502) { out += 3; continue; }
      const p = at + (sy * 502 + sx) * 4;
      for (let c = p; c < p + 3; c++) {
        const sum = source[c] + source[c+4] + source[c+8] +
          source[c+2008] + source[c+2012] + source[c+2016] +
          source[c+4016] + source[c+4020] + source[c+4024];
        pixels[out++] = (sum + 4) / 9;
      }
    }
  }
  filled[index] = 1;
}

function strip(frames, from, full = false, alert = false) {
  for (let i = 0; i < frames.count; i++) {
    clock(from + i * frames.period);
    capture(frames.first + i, full, alert);
  }
}
function playClip(name, frames, mood, full = false) {
  start(idle(mood));
  clock(1000);
  assert.ok(step({ t: 'dbg.clip', name })?.ok, name);
  strip(frames, 1020, full);
}

// The gel deals its own takes. Use its reported number, never assume
// that several captures from a fresh boot will deal different takes.
function recordWork(act, mood) {
  const frames = workStrips[act], state = { ...desk, act, mood };
  start(state);
  const durations = [0, 1, 2].map(i => recipe({state: act === 'tool_use' ? 'working' : act}, i).r.duration);
  const seen = new Set();
  assert.equal(durations.reduce((a, b) => a + b), frames.count * frames.period);
  // The first take begins with the body entering the desk from idle.
  // Wait for a fresh deal so that transition never repeats mid-loop.
  let previous = status().look_variant, offset = 0, remaining = 0;
  for (let t = 0; t < 50000 && seen.size < 3; t += frames.period) {
    if (t && t % 10000 === 0) step(state);
    clock(t);
    const variant = status().look_variant;
    if (variant !== previous) {
      previous = variant;
      // Keep consecutive takes in the order they played. Sorting by
      // number would cut the continuous motion of the rig between takes.
      if (seen.has(variant)) {
        seen.clear();
        offset = 0;
      }
      remaining = durations[variant - 1] / frames.period;
      assert.ok(Number.isInteger(remaining));
    }
    if (remaining > 0) {
      capture(frames.first + offset++);
      if (!--remaining) seen.add(variant);
    }
  }
  assert.equal(seen.size, 3, mood + '/' + act);
  assert.equal(offset, frames.count);
}

// Touch the dome, away from the nose. Sample the stroke midway so the
// board sees the finger travel. A third distinct tap earns the complaint.
function recordTouch(name, mood) {
  start(idle(mood));
  const stroke = name === 'stroke', last = name === 'tap_spam' ? 2000 : 1000;
  for (let at = 1000; at <= last; at += 500) {
    clock(at);
    step({t: 'dbg.touch', x: 192, y: 148, to_x: stroke ? 306 : 192, ms: 100});
    clock(at + 50);
    clock(at + 100);
  }
  const { anim, variant } = status().moment;
  assert.equal(anim, stroke ? 'gesture' : name);
  if (stroke) assert.equal(gestureNames[variant - 1], name);
  strip(touches[name], last + 120);
}

function recordCommon() {
  sheet(Object.values(touches).at(-1));
  start(idle('calm'));
  clock(1000);
  capture(stills.stopped.first);
  start(idle('sad'));
  clock(1000);
  step(finish(1, 'failure', 'sad'));
  clock(2100);
  capture(stills.failed.first);
  start(idle('happy'));
  clock(1000);
  capture(stills.tea.first);
  const won = new Set();
  for (let id = 1; id <= 4; id++) {
    const time = 1000 + (id - 1) * 4600;
    clock(time);
    step(finish(id, 'success', 'happy'));
    const { variant, left_ms } = status().moment;
    const frames = wins[variant - 1];
    assert.equal(frames.count * frames.period, left_ms);
    won.add(variant);
    strip(frames, time + 20, true);
  }
  assert.equal(won.size, 4);
  assert.equal(knockClimbAtMs(clip('knock')), climbAt);
  for (const [kind, name] of Object.entries(asks)) {
    start(desk);
    clock(1000);
    const request = { ...ask, attn: { ...ask.attn, kind } };
    step(request);
    const opening = openings[kind];
    strip(opening, 1000, true, true);
    for (let t = opening.period * opening.count; t < climbAt; t += 100) {
      clock(1000 + t);
      if (t === 10000) step(request); // keep the link alive without replaying the opening
    }
    strip(reminders[kind], 1000 + climbAt, true, true);
    assert.equal(status().attn.id, ask.attn.id);
    // Waiting off the head, or with motion reduced, keeps just the pose.
    playClip(name, holds[kind], {question:'curious', approve:'calm', plan:'focused'}[kind]);
  }
  for (const [name, frames] of Object.entries(breaks)) {
    assert.equal(clip(name).ms, frames.count * frames.period);
    playClip(name, frames, name === 'idle-proud' ? 'proud' : 'happy', name === 'melt');
  }
  recordTouch('poked', 'amused');
  recordTouch('tap_spam', 'grumpy');
  recordTouch('stroke', 'pleased');
  save('crew.png');
}

function recordFace(mood) {
  sheet(Object.values(workStrips).at(-1));
  for (const act of acts) recordWork(act, mood);
  for (const tier of tiers) {
    start({ ...desk, mood, act:'tool_use', when: ['day', tier] });
    strip(workStrips[tier], 1000);
  }
  for (const act of chats) {
    start({ ...desk, mood, act });
    // Include the quiet lead-in and the return from the thinking move.
    strip(workStrips[act], 480);
  }
  save('crew-' + mood + '.png');
}

recordCommon();
for (const face of faces) recordFace(face);
core._sim_power(0);
writeFileSync(join(dist, 'crew-faces.json'), JSON.stringify(faces));

// Use one palette for a whole sheet, not a fresh one per pose. The gel's
// gradients keep their colours as it moves. Black must stay exactly black
// for the window's screen blend. Split the channel with most variance.
function colourBox(colours) {
  const sums = [0, 0, 0], squares = [0, 0, 0];
  let total = 0;
  for (const { rgb, weight } of colours) {
    total += weight;
    for (let c = 0; c < 3; c++) {
      sums[c] += rgb[c] * weight;
      squares[c] += rgb[c] * rgb[c] * weight;
    }
  }
  const mean = sums.map(sum => sum / total);
  const errors = squares.map((s, c) => s - sums[c] * mean[c]);
  const error = Math.max(...errors);
  return { colours, mean, error, axis: errors.indexOf(error) };
}

function indexed() {
  const table = new Map();
  for (let p = 0; p < pixels.length; p += 3) {
    const key = pixels.readUIntBE(p, 3);
    if (key) table.set(key, (table.get(key) ?? 0) + 1);
  }
  // Slightly favour small details, like the eyes and sparkles, over area.
  const colours = Array.from(table, ([key, count]) =>
    ({ key, rgb: [key >> 16, key >> 8 & 255, key & 255], weight: count ** .75 }));
  const boxes = [colourBox(colours)];
  while (boxes.length < 255 && boxes[0].error > 0) {
    const { colours, mean, axis } = boxes.shift();
    const low = [], high = [];
    for (const colour of colours) (colour.rgb[axis] < mean[axis] ? low : high).push(colour);
    boxes.push(colourBox(low), colourBox(high));
    boxes.sort((a, b) => b.error - a.error);
  }
  const palette = Buffer.from([0, 0, 0, ...boxes.flatMap(box => box.mean.map(Math.round))]);
  // The nearest swatch to a source colour can be across a partition.
  for (const { key, rgb: [r, g, b] } of colours) {
    let best = Infinity, index = 0;
    for (let i = 0; i < palette.length; i += 3) {
      const d = (r - palette[i]) ** 2 + (g - palette[i+1]) ** 2 + (b - palette[i+2]) ** 2;
      if (d < best) { best = d; index = i / 3; }
    }
    table.set(key, index);
  }
  table.set(0, 0);
  const rows = Buffer.alloc((width + 1) * height);
  for (let y = 0; y < height; y++) {
    let out = y * (width + 1) + 1; // PNG filter 0, then the palette indices
    for (let p = y * stride; p < (y + 1) * stride; p += 3)
      rows[out++] = table.get(pixels.readUIntBE(p, 3));
  }
  return { palette, rows };
}

function save(file) {
  assert.ok(filled.every(Boolean), file + ' has an incomplete take');
  const { palette, rows } = indexed();
  console.log(file, filled.length, 'frames');
  writeFileSync(join(dist, file), Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', u32(width), u32(height), Buffer.from([8, 3, 0, 0, 0])),
    chunk('PLTE', palette),
    chunk('IDAT', deflateSync(rows, { level: 9 })),
    chunk('IEND'),
  ]));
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
