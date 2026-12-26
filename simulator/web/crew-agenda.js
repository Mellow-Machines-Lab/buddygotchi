// The Windows companion's notification band (simulator/windows): on the Mac
// Boop acts each alert out, as on a board. The host owns the calendar and the deadline.
// Only the opaque token goes back. Neither string enters a board message.

// Only the page knows the actual glyph widths. Keep a joined emoji, a
// character with its marks, or a Hangul syllable intact at a cut.
const graphemes = new Intl.Segmenter(undefined, { granularity: 'grapheme' });

function prefix(text, width, measure) {
  let part = '';
  for (const { segment } of graphemes.segment(text)) {
    if (measure(part + segment) > width) break;
    part += segment;
  }
  return part;
}

export function fit(name, width, measure, suffix = '') {
  if (measure(name + suffix) <= width) return name + suffix;
  const tail = '…' + suffix;
  return prefix(name, width - measure(tail), measure).trimEnd() + tail;
}

const styles = {
  meeting:    { ink:'#99dcff' },
  reminder:   { ink:'#94e3de' },
  invitation: { ink:'#d0bdff' },
  cancelled:  { ink:'#c5cfda' },
  briefing:   { ink:'#b7d5ff' },
  mail:       { ink:'#ffcb96' },
};
const sampleRate = 11025;

// The host chooses the line. Only look up a local recording by ID. Keep
// each range distinct so a plain entry cannot borrow an explicit take.
export function notificationBank(index, bytes) {
  if (!Array.isArray(index) || !(bytes instanceof ArrayBuffer)) throw Error('Invalid notification bank');
  const bank = new Map();
  let end = 0;
  for (const {id, kind, offset, length, explicit} of [...index].sort((a,b) => a.offset - b.offset)) {
    if (typeof id !== 'string' || !/^[a-z0-9][a-z0-9._-]{0,95}$/.test(id) || bank.has(id) ||
        typeof kind !== 'string' || !Object.hasOwn(styles,kind) ||
        typeof explicit !== 'boolean' || (explicit && kind !== 'mail') ||
        !Number.isSafeInteger(offset) || offset < end || !Number.isSafeInteger(length) ||
        length <= 0 || length > 6 * sampleRate || offset + length > bytes.byteLength)
      throw Error('Invalid notification recording');
    end = offset + length;
    bank.set(id, {kind, explicit, pcm:new Uint8Array(bytes,offset,length)});
  }
  return bank;
}

function matches(take, card) {
  return take && take.kind === card.kind && (!take.explicit || (card.kind === 'mail' && card.explicit === true));
}
const x = 46, width = 410, height = 68;
const face = '-apple-system, system-ui, "PingFang SC", "Hiragino Sans", "Apple SD Gothic Neo", sans-serif';
const headingFont = '600 22px ' + face;
const detailFont = '700 23px ' + face;

// One short gesture as the band settles. No loop while Boop is working.
function symbol(g, kind, t) {
  const sway = Math.sin(t * Math.PI);
  g.save();
  g.lineWidth = 2.6;
  const line = (a,b,c,d) => { g.beginPath(); g.moveTo(a,b); g.lineTo(c,d); g.stroke(); };
  const ring = (a,b,r) => { g.beginPath(); g.arc(a,b,r,0,Math.PI*2); g.stroke(); };
  switch (kind) {
    case 'meeting':
      ring(0,0,13);
      line(0,0,6,4);
      g.rotate((t-1) * Math.PI);
      line(0,0,0,-9);
      break;
    case 'reminder':
      g.rotate(.32 * Math.sin(t * Math.PI * 4) * (1-t));
      line(0,-12,0,-10);
      g.beginPath();
      g.moveTo(-11,7); g.quadraticCurveTo(-8,3,-8,-2);
      g.arc(0,-2,8,Math.PI,Math.PI*2);
      g.quadraticCurveTo(8,3,11,7); g.closePath(); g.stroke();
      line(-2,11,2,11);
      break;
    case 'mail':
    case 'invitation':
      g.translate(0,-3*sway);
      g.beginPath(); g.roundRect(-13,-9,26,19,4); g.stroke();
      line(-12,-6,0,3-7*sway); line(0,3-7*sway,12,-6);
      if (kind === 'mail') {
        g.fillStyle = g.strokeStyle;
        g.beginPath(); g.arc(12,-9,4+2*sway,0,Math.PI*2); g.fill();
      }
      break;
    case 'cancelled':
      g.beginPath(); g.roundRect(-12,-10,24,22,4); g.stroke();
      line(-6,-13,-6,-8); line(6,-13,6,-8);
      line(-6,2,6,2);
      break;
    case 'briefing':
      line(-12,7,12,7);
      g.translate(0,5*(1-t));
      g.beginPath(); g.arc(0,0,6,Math.PI,Math.PI*2); g.stroke();
      for (let i=0; i<5; ++i) {
        line(-10,0,-13,0);
        g.rotate(Math.PI/4);
      }
  }
  g.restore();
}

export class AgendaSign {
  constructor(crew, say, render) {
    this.crew = crew;
    this.say = say;
    this.render = render;
    this.reset();
  }

  reset() {
    this.token = null;
    this.afterHello = this.holdUntil = 0;
    this.offer(null);
  }

  hide() {
    this.started = this.y = this.cue = null;
  }

  offer(card, now = performance.now()) {
    if (!Number.isSafeInteger(card?.token) || !Object.hasOwn(styles,card.kind) ||
        typeof card.heading !== 'string' || typeof card.detail !== 'string') {
      this.card = this.labels = null;
      this.hide();
      return;
    }
    if (this.token !== card.token) {
      this.token = card.token;
      this.opened = this.seen = this.sounded = this.lateSounded = false;
      this.holdUntil = 0;
      this.hide();
    }
    if (this.opened) return;
    if (card.heading !== this.card?.heading || card.detail !== this.card?.detail) this.labels = null;
    // A line the host gives late (Boop's own words never came): the take
    // alone, once, while the card still shows. Before it showed, the
    // first draw plays it with the ding as usual.
    const late = card.late === true && card.voice && !this.card?.voice && this.sounded && !this.lateSounded;
    // Boop's own words for it (one voice) were owed and are said now: the
    // band stays over their Moment while they play.
    if (this.card?.owed === true && card.owed !== true) this.holdUntil = now + 6000;
    this.card = card;
    if (late) {
      this.lateSounded = true;
      const take = this.voices?.get(card.voice);
      if (matches(take,card) && this.crew.agendaVolume > 0)
        this.cue = { voice:take, id:card.voice, at:0, when:now, from:now, late:true };
    }
    this.until = now + 3000; // The Mac renews the offer every second.
  }

  allowed(now) {
    if (now >= this.until) this.offer(null);
    const c = this.crew;
    if (!this.card || !c.agendaAllowed || !c.backlight || c.faceDown || c.previewID ||
        c.suspended || c.quietMotion || c.attention || c.live.head || c.listening ||
        now < c.replyUntil || c.presenting || now < this.afterHello) return false;
    // Its own line, owed, playing or played late as its take, is the one
    // Moment the band stays over.
    if (this.card.owed === true || now < this.holdUntil || this.cue?.late) return true;
    for (const moment of c.moments.values()) if (!moment.call) return false;
    return true;
  }

  draw(g, now) {
    // The hello can finish before the Mac has even offered today's summary.
    for (const m of this.crew.moments.values()) if (m.greeting) this.afterHello = now + 1000;
    if (!this.card) return;
    if (!this.allowed(now)) { this.hide(); return; }
    const {kind, heading, detail} = this.card, {ink} = styles[kind];
    if (this.started == null) {
      this.started = now;
      const take = this.voices?.get(this.card.voice);
      const voice = matches(take,this.card) ? take : null;
      if (!this.sounded && this.crew.agendaVolume > 0)
        this.cue = { voice, id:this.card.voice, at:0, when:now };
      this.sounded = true;
    }
    const age = now - this.started, reduced = this.crew.reduced.matches;
    const t = reduced ? 1 : Math.min(1, age / 300);
    this.y = Math.round(12 - 82 * (1-t)**3 + 4 * Math.sin(Math.PI*t));
    g.save();
    g.beginPath(); g.roundRect(0,0,502,410,110); g.clip();
    g.translate(x,this.y);
    g.fillStyle = '#0d1926';
    g.strokeStyle = ink;
    g.lineWidth = 2;
    g.lineJoin = g.lineCap = 'round';
    g.beginPath(); g.roundRect(1,1,width-2,height-2,21); g.fill();
    g.globalAlpha = .58;
    g.stroke();
    g.globalAlpha = 1;
    g.save();
    g.translate(34,34);
    g.fillStyle = ink + '20';
    g.beginPath(); g.arc(0,0,23,0,Math.PI*2); g.fill();
    symbol(g,kind,reduced ? 1 : Math.min(1, age/780));
    g.restore();
    g.textAlign = 'left'; g.textBaseline = 'middle';
    g.font = headingFont;
    if (!this.labels) {
      const cut = s => fit(s,300,text => g.measureText(text).width);
      const top = cut(heading);
      g.font = detailFont;
      this.labels = [top,cut(detail)];
      g.font = headingFont;
    }
    g.fillStyle = ink;
    g.fillText(this.labels[0],67,detail ? 21 : 34);
    g.font = detailFont;
    g.fillStyle = '#f4f8ff';
    g.fillText(this.labels[1],67,47);
    g.lineWidth = 2.8;
    g.beginPath(); g.moveTo(379,40); g.lineTo(391,28);
    g.moveTo(380,28); g.lineTo(391,28); g.lineTo(391,39); g.stroke();
    g.restore();
    if (!this.seen && age >= 1100) {
      this.seen = true;
      this.say({agendaSeen:this.token});
    }
  }

  touch(px, py, now = performance.now()) {
    if (this.y == null || px < x || px > x+width || py < this.y || py > this.y+height) return false;
    if (this.allowed(now)) {
      this.opened = true;
      this.offer(null);
      this.say({agendaOpen:this.token});
    }
    return true;
  }

  // Use only a spare buffer on the board's own speaker. Foreground audio,
  // mute or a higher-priority Moment drops the rest of this gesture.
  buffer(now, audio, length, rate, foreground = false) {
    const cue = this.cue;
    if (!cue) return null;
    const volume = this.crew.agendaVolume;
    if ((!audio && !foreground) || !(volume > 0) ||
        now < cue.when || now-cue.when > 260 || (!cue.at && now-(cue.from ?? this.started) >= 2400) ||
        !this.allowed(now) ||
        (cue.voice && (this.card.voice !== cue.id || !matches(cue.voice,this.card)))) {
      this.cue = null;
      return null;
    }
    cue.when = now;
    // Let a short board sound finish. Only a completely unplayed
    // notification may wait, and only while its sign is still on screen.
    if (foreground) {
      if (cue.at) this.cue = null;
      return null;
    }
    // Same two notes and gain as gel's request reveal. No knocks or repeats.
    cue.samples ??= cue.late ? [] : this.render?.('ding',{sampleRate:rate,gain:.45}).data ?? [];
    const pcm = cue.voice?.pcm;
    const start = cue.samples.length ? cue.samples.length + Math.round(rate * .09) : 0;
    const end = pcm ? start + Math.ceil(pcm.length * rate / sampleRate) : cue.samples.length;
    if (!end) { this.cue = null; return null; }
    const out = audio.createBuffer(1,length,rate), channel = out.getChannelData(0);
    const gain = Math.min(1,volume/10);
    for (let i=0; i<length && cue.at<end; ++i,++cue.at) {
      if (cue.at < cue.samples.length) channel[i] = gain * cue.samples[cue.at];
      else if (cue.at >= start) {
        const at = (cue.at-start) * sampleRate / rate, k = Math.floor(at);
        const a = pcm[k]-128, b = (pcm[k+1] ?? 128)-128;
        const fade = Math.min(1,(cue.at-start)/(rate*.006),(end-1-cue.at)/(rate*.012));
        channel[i] = gain * .8 * fade * (a + (at-k)*(b-a)) / 128;
      }
    }
    if (cue.at === end) this.cue = null;
    return out;
  }
}
