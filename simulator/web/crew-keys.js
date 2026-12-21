// The Mac desk's background keys. The board still owns every foreground
// sound. Use the gel keyboard recipe, the work animation's clock and the
// same soft alternating paw beat as gel/painter.h. No timers per session.
import { workPhase } from './crew-motion.js';

const beat = 340; // ms between the gel's alternating soft paw strokes
const pitches = [1, .78, 1.25, .90, 1.12, .72, 1.36, .84, 1.18];
const typing = new Set(['working', 'tool_use']);
const light = new Set(['analyzing', 'terminal', 'chat_lean', 'chat_wondering']);

function makeDesk(id, voices) {
  // Keep the same key through row reordering. Allocate a distinct pitch
  // even to two IDs a multiple of nine apart.
  let voice = Math.abs(id) % pitches.length;
  while (voices.has(voice)) voice = (voice + 1) % pitches.length;
  let seed = Math.imul(id + 1, 0x9e3779b1) >>> 0;
  const random = () => ((seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296);
  return { id, voice, random, next: 0, left: 0, last: -Infinity };
}

export class DesktopKeys {
  desks = new Map();
  nextStrike = -Infinity;
  seen = -Infinity;
  clips = new Map();

  constructor(render) { this.render = render; }

  reset() {
    this.desks.clear();
    this.nextStrike = this.seen = -Infinity;
    this.tail = this.popTail = null;
  }

  contact(rows, clock, now, pace = 1) {
    // Only the current page (nine seats) or the enlarged desk can play.
    const active = rows.slice(0, pitches.length).filter(r => r.status === 'working' && (typing.has(r.act) || light.has(r.act)));
    const ids = new Set(active.map(r => r.id));
    for (const id of this.desks.keys()) if (!ids.has(id)) this.desks.delete(id);
    if (this.tail && !ids.has(this.tail.id)) this.tail = null;
    let pick;
    for (const row of active) {
      let desk = this.desks.get(row.id);
      if (!desk) {
        const voices = new Set(Array.from(this.desks.values(), d => d.voice));
        desk = makeDesk(row.id, voices);
        this.desks.set(row.id, desk);
      }
      const phase = workPhase(row, clock);
      const tick = Math.floor(phase / beat);
      const fresh = desk.tick == null || tick < desk.tick || tick > desk.tick + 1;
      desk.tick = tick;
      // Don't replay a missed contact, including the first frame after a stall.
      if (fresh) {
        desk.next = tick + 1;
        desk.left = 0;
        continue;
      }
      if (tick < desk.next || (phase % beat) / pace > 100 || now < this.nextStrike) continue;
      // When two paws land in a frame, give the quieter desk the next turn.
      if (!pick || desk.last < pick.desk.last) pick = {desk, soft: light.has(row.act)};
    }
    if (!pick) return;
    const {desk, soft} = pick, {random} = desk;
    const start = !desk.left;
    if (start) {
      // Occasional uninterrupted flurries. An ordinary phrase lasts 2–3 keys.
      const roll = random();
      desk.left = soft ? (roll < .6 ? 1 : 2) : roll < .12 ? 6 + Math.floor(random() * 3) : roll < .65 ? 2 : 3;
    }
    desk.left--;
    desk.next = desk.tick + (desk.left ? 1 : 3 + Math.floor(random() * 2) + (soft ? 1 : 0));
    desk.last = now;
    // Let busy desks breathe between runs. The break comes after a key,
    // so it never moves another contact away from the animation beat.
    const breath = !desk.left && active.length >= 3 && random() < .42;
    this.nextStrike = now + 84 + random() * (active.length > 3 ? 240 / active.length : 28)
      + (breath ? (150 + random() * 260) * 3 / active.length : 0);
    return { id: desk.id, voice: desk.voice, start, variant: Math.floor(random() * 3),
      gain: (soft ? .65 : start ? 1 : .82) * (.9 + random() * .15) / Math.pow(active.length, .19) };
  }

  buffer(crew, now, audio, length, rate) {
    // The shared speaker passes null when muted or a firmware buffer is
    // playing. Discard tails and pending patterns instead of resuming them.
    const poke = crew.pokeSound;
    crew.pokeSound = null;
    if (!audio || now - this.seen > 200 || now < this.seen) this.reset();
    if (!audio) return null;
    this.seen = now;
    const rows = crew.soundingDesks(now);
    if (!rows.length) { this.reset(); return null; }
    // A poke is a soft accent over the next key, never a pause in the
    // work clock. The speaker can still silence both for speech or alerts.
    if (this.popTail && !rows.some(r => r.pet === this.popTail.pet)) this.popTail = null;
    if (poke && now - poke.at < 150 && rows.some(r => r.pet === poke)) {
      if (!this.pop) this.pop = this.render('poke', {sampleRate: rate, gain: .42}).data;
      this.popTail = {pet: poke, samples: this.pop, at: 0, gain: 1};
    }
    const key = this.contact(rows, crew.live.workTime(now), now, crew.live.pace);
    if (key) {
      const index = key.voice * 3 + key.variant;
      let samples = this.clips.get(index);
      if (!samples) {
        samples = this.render('keyboard', {sampleRate: rate, seed: 53 + index, variant: key.variant,
          voice: key.voice, pitch: pitches[key.voice], gain: .48}).data;
        this.clips.set(index, samples);
      }
      this.tail = {id: key.id, samples, at: 0, gain: key.gain};
    }
    if (!this.tail && !this.popTail) return null;
    const out = audio.createBuffer(1, length, rate), channel = out.getChannelData(0);
    for (const part of ['tail','popTail']) {
      const tail = this[part];
      if (!tail) continue;
      const level = tail.gain * crew.workVolume / 10;
      for (let j = 0; j < length && tail.at < tail.samples.length; ++j)
        channel[j] = Math.max(-1, Math.min(1, channel[j] + tail.samples[tail.at++] * level));
      if (tail.at === tail.samples.length) this[part] = null;
    }
    return out;
  }
}
