// Local Mac work expressions. The same BOOPVOX1 samples, gain steps and
// two output samples per byte as the board. Never start another audio clock.
import { subduedMood } from './crew.js';

export function workBank(index, bytes, render = globalThis.SlimeSFX?.render) {
  const view = new DataView(bytes), decoder = new TextDecoder();
  const word = at => view.getUint32(at, true);
  const str = (at, n) => decoder.decode(new Uint8Array(bytes, at, n)).split('\0')[0];
  const count = word(24), takes = new Map(), bright = new Set(index.bright);
  if (str(0, 8) !== 'BOOPVOX1' || str(8, 16) !== index.version || word(28) !== 128 ||
      word(32) !== 64 || word(36) !== 11025 || count !== Object.keys(index.routes).length)
    throw Error('Work voice version mismatch');
  for (let i = 0; i < count; ++i) {
    const p = 64 + i * 128, id = str(p, 72);
    const [kind, delivery] = index.routes[id] ?? [];
    const at = word(p + 108), size = word(p + 112);
    if (!kind || !delivery || at < 64 + count * 128 || size < 3308 || size > 25358)
      throw Error('Invalid work voice');
    if (!takes.has(kind)) takes.set(kind, []);
    takes.get(kind).push({text: str(p + 72, 36), delivery, pcm: new Uint8Array(bytes, at, size)});
  }
  if (!index.kinds?.length || ['focus','happy','play','sad','cross','snag','start'].some(k => !takes.has(k)))
    throw Error('Incomplete work expression bank');
  if (render) for (let variant = 0; variant < 3; ++variant) {
    const {data} = render('vroom', {variant, sampleRate:11025, gain:.65});
    const pcm = Uint8Array.from(data, x => Math.round(128 + 127 * x));
    takes.get('play').push({text:'Vroom vroom!', delivery:'playful', pcm});
  }
  return { takes, bright, kinds:new Set(index.kinds) };
}

export class WorkVoices {
  desks = new Map();
  playing = [];
  recent = [];
  setbacks = new Map();
  newcomers = new Set();
  nextWord = 0;
  next = 0;

  constructor(bank, random = Math.random, onFirstLine = null) {
    this.bank = bank;
    this.random = random;
    this.onFirstLine = onFirstLine;
  }

  reset() {
    this.desks.clear();
    this.setbacks.clear();
    this.newcomers.clear();
    this.playing = [];
    this.next = 0;
  }

  expression(mood, feelings, first) {
    const low = subduedMood(mood, feelings);
    if (low) return low;
    const {happy=0, proud=0, playful=0, company=0, tired=0, tense=0, focused=0,
      lonely=0, cross=0, sad=0, temperament} = feelings;
    if (tired >= .5 || mood === 'tired' || mood === 'sleepy') return 'sad';
    if (tense >= .5 || mood === 'tense') return 'focus';
    if (first && this.random() < .12) return 'start';
    const joy = this.bank.bright.has(mood) ? .72 : .07;
    const energy = joy + .35*happy + .18*proud + .4*playful + .1*company -
      .18*(focused + lonely) - .22*(tired + tense + cross + sad) +
      .1*(temperament === 'cheeky') - .1*(temperament === 'grumpy');
    if (this.random() >= Math.min(.92, energy)) return 'focus';
    const play = .22 + .4*playful + .2*(mood === 'mischievous') + .15*(temperament === 'provocative')
      - .12*(temperament === 'gentle');
    return this.random() < play ? 'play' : 'happy';
  }

  start(row, now, mood, paired, feelings = {}, snag = false) {
    const first = !paired && this.newcomers.has(row.id) && now - row.since < 40000 && now >= this.nextWord &&
      !this.recent.includes('On it!');
    const group = snag ? 'snag' : this.expression(mood, feelings, first);
    this.newcomers.delete(row.id);
    if (group === 'start') this.nextWord = now + 240000;
    // Share the history across desks, deliveries and generated variants.
    const options = this.bank.takes.get(group);
    const fresh = options.filter(t => !this.recent.includes(t.text));
    const pool = fresh.length ? fresh : options;
    const take = pool[Math.floor(this.random() * pool.length)];
    this.recent = [take.text, ...this.recent].slice(0,4);
    const pair = !paired && ['play','happy','focus'].includes(group) && this.random() < .08;
    this.playing.push({id:row.id, kind:row.workKind, group, take, at:0, pair});
    this.desks.set(row.id, now + 75000 + this.random() * 45000);
    this.next = now + 24000 + this.random() * 16000;
  }

  buffer(crew, now, audio, length, rate, keys) {
    // Keep deadlines across short foreground effects, never resume a
    // partial word. A sleeping page or a hidden desk starts fresh.
    if (now - this.seen > 1000 || now < this.seen) this.reset();
    this.seen = now;
    const rows = crew.soundingDesks(now).filter(row => row?.status === 'working' &&
      this.bank.kinds.has(row.workKind));
    for (const id of this.desks.keys()) if (!rows.some(r => r.id === id)) {
      this.desks.delete(id);
      this.setbacks.delete(id);
      this.newcomers.delete(id);
    }
    for (const row of rows) if (!this.desks.has(row.id)) {
      this.desks.set(row.id, now + 16000 + this.random() * 12000);
      // Resuming after a call or a page switch isn't a new assignment.
      if (Number.isFinite(row.since) && now - row.since < 12000) this.newcomers.add(row.id);
      // No replay on wake, page turn or return from an alert.
      this.setbacks.set(row.id, row.setbackAt);
    }
    if (!audio || rate !== 22050 || !rows.length ||
        rows.some(r => r.pet && now - r.pet.at < r.pet.strip.count * r.pet.strip.period)) {
      this.playing = [];
      return keys;
    }
    this.playing = this.playing.filter(v => rows.some(r => r.id === v.id && v.kind === r.workKind));
    const first = this.playing[0];
    // A second due worker can catch the last 140 ms. It cannot hand off
    // again. All other starts wait for the shared room cooldown.
    const pair = first?.pair && this.playing.length === 1 &&
      first.take.pcm.length * 2 - first.at <= Math.floor(rate * .14);
    // A fresh snag can speak before its desk is due, but never over
    // another voice or during the shared cooldown. Let old misses go.
    const recentSnag = r => now - r.setbackSince < 5000;
    const snag = !first && now >= this.next && rows.find(r => recentSnag(r) &&
      now - r.setbackSince >= 350 && r.setbackAt !== this.setbacks.get(r.id));
    if (snag) {
      this.setbacks.set(snag.id, snag.setbackAt);
      this.start(snag, now, crew.mood, false, crew.feelings, true);
    } else if (pair || (!first && now >= this.next)) {
      const due = rows.filter(r => !recentSnag(r) && this.desks.get(r.id) <= now)
        .sort((a, b) => this.desks.get(a.id) - this.desks.get(b.id));
      if (due.length) this.start(due[0], now, crew.mood, !!pair, crew.feelings);
    }
    if (!this.playing.length) return keys;
    const out = keys ?? audio.createBuffer(1, length, rate), channel = out.getChannelData(0);
    const gain = Math.floor(crew.workVolume * 256 / 10);
    if (keys) for (let j = 0; j < length; ++j) channel[j] *= .4;
    for (const voice of this.playing) {
      const pcm = voice.take.pcm;
      for (let j = 0; j < length && voice.at < pcm.length * 2; ++j) {
        const i = voice.at++, k = i >> 1, a = pcm[k] - 128;
        const sample = (i & 1) ? Math.trunc((a + (pcm[k + 1] ?? 128) - 128) / 2) : a;
        const level = this.playing.length === 2 ? .38 : .58;
        channel[j] = Math.max(-1, Math.min(1, channel[j] + ((sample * gain) >> 8) * level / 128));
      }
    }
    if (this.onFirstLine && this.playing.some(v => v.at === v.take.pcm.length * 2)) {
      this.onFirstLine();
      this.onFirstLine = null;
    }
    this.playing = this.playing.filter(v => v.at < v.take.pcm.length * 2);
    return out;
  }
}
