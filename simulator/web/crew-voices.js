// Optional, local Mac work lines. The same BOOPVOX1 samples, gain steps and
// two output samples per byte as the board. Never start another audio clock.
import { subduedMood } from './crew.js';

export function workBank(index, bytes) {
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
  return { takes, bright };
}

export class WorkVoices {
  desks = new Map();
  playing = [];
  recent = new Map();
  next = 0;

  constructor(bank, random = Math.random, onFirstLine = null) {
    this.bank = bank;
    this.random = random;
    this.onFirstLine = onFirstLine;
  }

  reset() {
    this.desks.clear();
    this.playing = [];
    this.next = 0;
  }

  start(row, now, mood, paired, feelings = {}) {
    const {happy=0, proud=0, playful=0, company=0, tired=0, tense=0, focused=0,
      cross=0, sad=0, lonely=0, temperament} = feelings;
    // All work lines have two deliveries. Bias a take toward the room's
    // current mood without making an entire stretch of work sound alike.
    const bright = this.bank.bright.has(mood);
    const bias = .14*(happy + playful) + .08*(proud + company) -
      .12*(tired + tense + cross + sad) - .07*(focused + lonely) +
      .08*(temperament === 'cheeky') - .08*(temperament === 'grumpy') +
      .04*(temperament === 'provocative') - .04*(temperament === 'gentle');
    const contrast = this.lastDelivery === 'happy' ? -.09 : this.lastDelivery === 'calm' ? .09 : 0;
    const chance = Math.max(.1, Math.min(.9, (bright ? .7 : .3) + bias + contrast));
    const low = subduedMood(mood,feelings);
    const kind = row.workKind, delivery = !low && this.random() < chance ? 'happy' : 'calm';
    // Vary words even across deliveries. In a partial bank keep fresh
    // words ahead of tone, relaxing the oldest exclusion first.
    const takes = this.bank.takes.get(kind);
    const options = low ? takes.filter(t => t.delivery === 'calm') : takes;
    if (!options.length) return;
    const last = this.recent.get(kind) ?? [];
    let fresh = options.filter(t => !last.includes(t.text));
    if (!fresh.length) fresh = options.filter(t => t.text !== last[0]);
    if (!fresh.length) fresh = options;
    const preferred = fresh.filter(t => t.delivery === delivery);
    const pool = preferred.length ? preferred : fresh;
    const take = pool[Math.floor(this.random() * pool.length)];
    this.recent.set(kind, [take.text, ...last].slice(0,2));
    this.lastDelivery = take.delivery;
    this.playing.push({id: row.id, kind, take, at: 0, pair: !paired && this.random() < .23});
    this.desks.set(row.id, now + 42000 + this.random() * 33000);
    this.next = now + 10000 + this.random() * 6000;
  }

  buffer(crew, now, audio, length, rate, keys) {
    // Keep deadlines across short foreground effects, never resume a
    // partial word. A sleeping page or a hidden desk starts fresh.
    if (now - this.seen > 1000 || now < this.seen) this.reset();
    this.seen = now;
    const rows = crew.soundingDesks(now).filter(row => row?.status === 'working' &&
      this.bank.takes.has(row.workKind));
    for (const id of this.desks.keys())
      if (!rows.some(r => r.id === id)) this.desks.delete(id);
    for (const row of rows)
      if (!this.desks.has(row.id)) this.desks.set(row.id, now + 12000 + this.random() * 9000);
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
    if (pair || (!first && now >= this.next)) {
      const due = rows.filter(r => this.desks.get(r.id) <= now)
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
        const level = this.playing.length === 2 ? .50 : .80;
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
