// The Mac's automatic view. Each thread owns a marker and its own place
// in the queue, regardless of its current name or position in the snapshot.
const palette = ['#57acff','#ff85ad','#3edabc','#b190ff','#ff9554','#98db67','#ffe6ae','#ef70e5','#93a1ff',
  '#fa7769','#68b997','#ebadff','#b6d4ff','#ffc898','#a0ece8','#d491be','#d8ef99','#84afed'];
const rank = row => row.status === 'waiting' ? 0 : row.status === 'working' ? 1 : 2;
const byStart = (a,b) => b.started - a.started;
// Use the host's steady clock and tie-breaker, even if two snapshots
// reached the renderer at slightly different times (SessionTracker.grouped).
const byWait = (a,b) => (Number.isFinite(a.requestedAt) && Number.isFinite(b.requestedAt)
  ? a.requestedAt-b.requestedAt : a.since-b.since) || a.request-b.request;
const priority = (a,b) => rank(a)-rank(b) || (rank(a) === 0 ? byWait(a,b) :
  rank(a) === 1 ? byStart(a,b) : b.since-a.since);
const perPage = 9;
export const labelY = 248;

export class ThreadRow {
  order = [];
  page = 0;
  serial = 0;
  hold = 0;
  centers = new Map();

  // Apply once per snapshot. Only real starts change recency. Polls,
  // renames, tool calls and replies to a question keep a thread's identity.
  update(rows) {
    if (rows === this.snapshot) return;
    const last = new Map(this.order.map(r => [r.id,r]));
    const taken = new Set(rows.map(r => last.get(r.id)?.tint));
    const next = rows.map((row,i) => {
      const prior = last.get(row.id);
      let tint = prior?.tint;
      if (!tint) {
        tint = palette.find(c => !taken.has(c)) ?? palette[Math.abs(row.id)%palette.length];
        taken.add(tint);
      }
      const start = !prior || (rank(prior) === 2 && rank(row) === 1);
      return {...row, source:row, tint, started:start ? this.serial+rows.length-i : prior.started};
    });
    // Preserve the snapshot order for simultaneous arrivals.
    const before = this.serial;
    this.serial += rows.length;
    this.order = next.sort(priority);
    this.snapshot = rows;
    const head = this.order[0];
    const previous = next.find(r => r.id === this.center);
    if (!previous) {
      this.center = head?.id;
      this.page = 0;
      this.manual = this.pending = null;
      this.hold = 0;
    }
    const selected = next.find(r => r.id === this.manual);
    if (!selected || selected.status !== this.manualStatus || selected.request !== this.manualRequest)
      this.manual = null;
    const front = head?.status === 'waiting' ? head : null;
    const newest = next.find(r => r.started > before && r.status === 'working');
    if (front && (front.id !== this.head || front.request !== this.request)) {
      this.pending = front.id;
      this.manual = null;
    } else if (!front && (this.head != null || newest)) {
      this.pending = (newest ?? head)?.id;
      this.manual = null;
    }
    this.head = front?.id;
    this.request = front?.request;
    if (this.pending != null && !next.some(r => r.id === this.pending && rank(r)<2)) this.pending = null;
    this.page = Math.min(this.page,Math.max(0,Math.ceil(next.length/perPage)-1));
  }

  select(id, now, pressRequest) {
    const target = this.order.find(r => r.id === id);
    if (!target) return;
    this.center = this.manual = id;
    this.manualStatus = target.status;
    this.manualRequest = target.request;
    this.pending = this.head != null && this.request !== pressRequest && this.head !== id ? this.head : null;
    if (this.pending != null) this.manual = null;
    this.hold = now + 1500;
    this.reveal(id);
  }

  reveal(id) {
    this.page = Math.max(0,Math.floor(this.order.findIndex(r => r.id === id)/perPage));
  }

  get visible() { return this.order.slice(this.page*perPage, this.page*perPage+perPage); }

  frame(desks, shot, now, reduced, down, speaker) {
    this.update(desks.rows);
    const find = id => this.order.find(r => r.id === id);
    let choice = find(speaker ?? desks.pinned ?? this.center) ?? this.order[0];
    if (!choice) return;
    if (speaker == null && desks.pinned == null && !down && now >= this.hold) {
      const head = find(this.head);
      const active = find(shot?.id);
      const manual = find(this.manual);
      // The first unanswered desk stays in front. A deliberate selection
      // lasts until the next event, including the host's scheduled reminder.
      if (this.pending != null) {
        choice = find(this.pending) ?? choice;
        this.pending = null;
      } else if (head) {
        if (shot?.reminder && active === head) this.manual = null;
        choice = find(this.manual) ?? head;
      } else if (active && shot.at >= this.hold) {
        choice = active;
      } else if (manual) {
        choice = manual;
      } else if (rank(choice) === 2 && this.order.some(r => rank(r) === 1) &&
                 (choice.status !== 'done' || now-choice.since > 3000 || reduced)) {
        this.manual = null;
        choice = this.order.find(r => rank(r) === 1);
      } else if (this.borrowed && !active) {
        choice = this.order[0];
      }
      this.borrowed = !!active && choice === active && !head;
    }
    if (speaker != null || this.center !== choice.id || this.shown !== choice.id) this.reveal(choice.id);
    this.center = desks.focus = choice.id;
    // Keep the hit map still through a touch. If a session disappears
    // before release its ID will fail the roster check.
    if (down?.row === this && this.slots) return choice;
    const rows = this.visible;
    // Give two or three thread titles more room without enlarging the gel.
    const step = Math.min(140, (this.order.length>perPage ? 410 : 438)/rows.length);
    const shift = !reduced;
    const centers = new Map();
    this.slots = rows.map((row,i) => {
      const goal = 251 + (i - (rows.length-1)/2)*step;
      const old = this.centers.get(row.id);
      const pos = shift && old && old.goal !== goal ? {from:old.x,at:now,goal} :
        shift && old ? old : {from:goal,at:now,goal};
      pos.x = goal + (pos.from-goal) * Math.max(0, 1-(now-pos.at)/220)**3;
      centers.set(row.id,pos);
      return {row,x:pos.x,w:step};
    });
    this.centers = centers;
    if (this.shown !== choice.id) {
      this.changed = this.shown == null || reduced ? -Infinity : now;
      this.shown = choice.id;
    }
    return choice;
  }

  hit(x,y,preview) {
    if (x<0 || y<0 || x>=502 || y>=410) return;
    if (preview && y<52) return 'exit';
    if (this.badge && y<68 && x>=this.badge && x<=454) return 'wait';
    if (y<40) return null;
    if (y>=300) {
      if (this.order.length>perPage && (x<43 || x>459)) return x<43 ? 'prev' : 'next';
      const near = this.slots.reduce((a,b) => Math.abs(b.x-x) < Math.abs(a.x-x) ? b : a);
      return Math.abs(near.x-x) <= near.w/2 ? near.row.id : null;
    }
    // Keep a gap on either side of the link. Tapping the keyboard
    // or a thumbnail must never open the thread.
    if (y>=labelY-17)
      return y<290 && !preview && x>=this.left && x<=this.right ? 'open' : null;
    if (y>=labelY-26) return null;
    if (x>=61 && x<=441) return 'body';
  }

  // Reorder inside a priority group. Requests always keep their wait order.
  move(id,to) {
    const a = this.order.findIndex(r => r.id===id), b = this.order.findIndex(r => r.id===to);
    if (a<0 || b<0 || a===b || this.order[a].status!=='working' || this.order[b].status!=='working') return;
    this.order.splice(b,0,this.order.splice(a,1)[0]);
    this.order.filter(r => r.status==='working').reverse().forEach(r => { r.started=++this.serial; });
  }

  turn(by) {
    const n = Math.ceil(this.order.length/perPage);
    if (n>1) this.page = (this.page+by+n)%n;
  }
}

// One local control, shared by the ordinary Mac screen and the thread row.
// The host supplies the status and an optional one-shot announcement. No queries on tap.
const modeInks = {standard:'#b6cadd', pending:'#c8b7ff', ready:'#72d6ff', active:'#7af0c6', trouble:'#ffac91'};
const modeX = 77, modeY = 49;
function sparkle(g, x, y, r, outline) {
  const k = r*.16;
  g.beginPath();
  g.moveTo(x,y-r);
  g.quadraticCurveTo(x+k,y-k,x+r,y);
  g.quadraticCurveTo(x+k,y+k,x,y+r);
  g.quadraticCurveTo(x-k,y+k,x-r,y);
  g.quadraticCurveTo(x-k,y-k,x,y-r);
  g.closePath();
  if (outline) g.stroke(); else g.fill();
}

// A short, silent lighting pass over the live gel. The rig keeps its
// work clock, paws and expression. No synthetic win, touch or mood change.
const reveals = [
  {words:'Ta-da!', light:'#ffcf6b', bright:'#fff4b8'},
  {words:'Woohoo!', light:'#60ffcb', bright:'#ccfffa'},
  {words:'Whoa!', light:'#bf96ff', bright:'#ffe2ff'}
];
const unit = n => Math.max(0,Math.min(1,n));
const easeOut = t => 1-(1-unit(t))**3;
const revealMs = 3200;
const tau = 2*Math.PI;

function light(g,x,y,r,color,alpha) {
  const halo = g.createRadialGradient(x,y,0,x,y,r);
  halo.addColorStop(0,color);
  halo.addColorStop(1,color+'00');
  g.fillStyle = halo;
  g.globalAlpha = alpha;
  g.fillRect(x-r,y-r,r*2,r*2);
}

// The spark at the badge travels to the crown, then blooms outwards.
// All geometry in panel coordinates. The caption and desk row are below
// the clip, and the middle of the face stays free of particles.
function illuminate(g,strip,kind,t) {
  const {words,light:ink,bright} = reveals[kind];
  const x=251, y=strip ? 131 : 195, rx=strip ? 126 : 155, ry=strip ? 95 : 118;
  const burst = easeOut((t-360)/1250);
  const envelope = unit(t/300)*unit((2450-t)/950);
  g.save();
  g.beginPath(); g.rect(0,0,502,strip ? 226 : 323); g.clip();
  g.globalCompositeOperation = 'screen';
  const travel = unit(t/470);
  if (t<660) {
    for (let i=7;i>=0;i--) {
      const u=unit(travel-i*.038);
      const sx=modeX+(x-modeX)*u, sy=modeY+(y-ry-modeY)*u+38*Math.sin(Math.PI*u);
      light(g,sx,sy,22,ink,(8-i)*.052*unit((660-t)/210));
      g.fillStyle=bright;
      sparkle(g,sx,sy,i ? 4-i*.45 : 12,false);
    }
  }
  // The additive sweep brightens the existing live material. Black stays
  // black under color-dodge, so this never draws a second silhouette.
  if (t>220 && t<1420) {
    const band = y+ry+70-(2*ry+140)*(t-220)/1200;
    const sweep=g.createLinearGradient(x-15,band-60,x+15,band+60);
    sweep.addColorStop(0,ink+'00'); sweep.addColorStop(.5,ink); sweep.addColorStop(1,ink+'00');
    g.globalCompositeOperation='color-dodge';
    g.globalAlpha=.44*envelope;
    g.fillStyle=sweep; g.fillRect(0,0,502,330);
    g.globalCompositeOperation='screen';
  }
  if (t>=340) {
    const bloom = unit((t-340)/230)*envelope;
    // A sunburst, two stardust trails, or rising curtains of light.
    for (let i=0;i<24;i++) {
      const a=tau*i/24;
      const p=(t/1450+i*.618)%1;
      const radius=.84+burst*(.45+.28*(i%3)/2);
      let sx,sy,d;
      if (kind===0) {
        sx=x+rx*Math.cos(a)*radius; sy=y+ry*Math.sin(a)*radius;
        d=.18+.82*Math.sin(p*Math.PI)**2;
      } else if (kind===1) {
        const u=(i%12)/12, arc=t*.0039-u*1.85+(i>=12 ? Math.PI : 0);
        sx=x+rx*1.26*Math.cos(arc); sy=y+ry*.88*Math.sin(arc)+.18*(x-sx);
        d=(1-u)**1.5;
      } else {
        sx=x+(i%2 ? 1 : -1)*(rx+18+54*Math.sin(a*3+p)**2+9*Math.sin(t*.003+a));
        sy=y+ry*(1-2.25*p);
        d=Math.sin(p*Math.PI)**2;
      }
      const color=i%3 ? ink : '#85eaff';
      if (kind===0 || kind===2) {
        const length = kind===0 ? .19*(1-burst*.65) : .36;
        g.globalAlpha=.65*bloom*d;
        g.strokeStyle=color; g.lineWidth=i%3 ? 2 : 3; g.lineCap='round';
        g.beginPath(); g.moveTo(sx,sy);
        g.lineTo(kind===0 ? sx+(x-sx)*length : sx,kind===0 ? sy+(y-sy)*length : sy+ry*length); g.stroke();
      }
      light(g,sx,sy,15+16*d,color,bloom*d*.42);
      g.fillStyle=i%3 ? bright : '#ffffff'; g.globalAlpha=bloom*d;
      sparkle(g,sx,sy,2+d*(i%4 ? 4 : 9),false);
    }
    // Glints on the two shoulders of the gel, away from eyes and keys.
    for (const side of [-1,1]) {
      const pulse = Math.sin(unit((t-(side<0?430:710))/1150)*Math.PI);
      const sx=x+side*rx*.75, sy=y-ry*.52;
      light(g,sx,sy,52,ink,pulse*.56);
      g.fillStyle='#fff'; g.globalAlpha=pulse;
      sparkle(g,sx,sy,pulse*15,false);
      sparkle(g,sx+side*15,sy-11,pulse*6,false);
    }
  }
  g.restore();

  if (t<560 || t>2240) return;
  const pop = easeOut((t-560)/190), fade = unit((2240-t)/360);
  g.save();
  g.translate(396, (strip ? 86 : 107) - (1-fade)*14);
  g.rotate(-.13);
  const scale = pop*(1+.12*Math.sin(unit((t-620)/300)*Math.PI));
  g.scale(scale,scale);
  g.globalAlpha=fade;
  g.font='800 25px -apple-system, system-ui, sans-serif';
  g.textAlign='center'; g.textBaseline='middle';
  const w=Math.min(125,g.measureText(words).width+26);
  g.fillStyle=bright; g.beginPath(); g.roundRect(-w/2,-21,w,42,20); g.fill();
  g.beginPath(); g.moveTo(-w*.32,15); g.lineTo(-w*.4,30); g.lineTo(-w*.1,17); g.fill();
  g.fillStyle='#102336'; g.fillText(words,0,0,w-18); g.restore();
}

export class ModeIndicator {
  constructor(say, random=Math.random) {
    this.say = say;
    this.random = random;
    this.until = 0;
  }

  set(title,style,announcement,now=performance.now()) {
    this.title = title;
    this.style = style;
    if (style!=='ready' && style!=='active') return this.cancelReveal();
    if (announcement) this.pending = {announcement, expires:now+12000};
  }

  reset() {
    this.pending = null;
    this.hide();
  }

  cancelReveal() {
    this.pending = null;
    if (this.reveal) this.close();
  }

  close() {
    this.reveal = null;
    if (this.until) this.say({modeExpanded:false});
    this.until = 0;
    this.right = modeX+39;
  }

  hide() {
    this.visible = false;
    this.press = null;
    this.close();
  }

  hit(x,y) {
    return this.visible && x>=modeX-39 && x<=this.right && Math.abs(y-modeY)<=33;
  }

  touch(x,y) {
    this.pending = null;
    if (!this.hit(x,y)) { this.close(); return false; }
    this.press = {x,y};
    return true;
  }

  move(x,y) {
    const p = this.press;
    if (p && (!this.hit(x,y) || Math.hypot(x-p.x,y-p.y)>14)) this.press = null;
  }

  release(now=performance.now()) {
    if (!this.press) return;
    this.press = null;
    if (this.until && !this.reveal) return this.close();
    // A tap mid-celebration asks for the precise service status.
    this.reveal = null;
    if (!this.until) this.say({modeExpanded:true});
    this.until = now+3000;
  }

  draw(g,c,agenda,now) {
    // Defer to real signs, the drawer and the primary board's action band.
    if (!this.title || !c.backlight || c.faceDown) return this.reset();
    if (c.suspended || c.listening || agenda.y != null ||
        (c.visible ? !c.strip : c.covered || c.attention)) return this.hide();
    this.visible = true;
    if (now>=this.until) this.close();
    if (this.pending || this.reveal) {
      // Wait briefly for an existing greeting, question or card. Once the
      // effect starts, interruptions dismiss it instead of restarting it.
      const blocked = c.attention || c.live?.head || c.covered || c.down || c.demo || c.previewID ||
        c.quietMotion || c.spot || now<c.replyUntil || this.press || c.focusRig?.reacting?.(now) ||
        c.live?.rows?.some(r => r.status==='waiting') || [...c.moments.values()].some(m=>!m.call);
      if (this.pending && now>=this.pending.expires) this.pending=null;
      if (blocked && this.reveal) this.close();
      if (!blocked && this.pending && !this.until) {
        const options = reveals.map((_,i)=>i).filter(i=>i!==this.previous);
        const kind = this.previous = options[Math.floor(this.random()*options.length)];
        this.reveal = {kind, start:now, text:this.pending.announcement, still:!!c.reduced?.matches};
        this.pending = null;
        this.until = now+revealMs;
        this.say({modeExpanded:true});
      }
    }
    const show=this.reveal, t=show ? now-show.start : 0;
    if (show && c.reduced?.matches) show.still=true;
    const animate=show && !show.still;
    const ink = show ? reveals[show.kind].bright : modeInks[this.style] ?? modeInks.standard;
    if (animate && t<2450) illuminate(g,c.visible,show.kind,t);
    const standard = this.style==='standard';
    g.save();
    g.font = '600 20px -apple-system, system-ui, sans-serif';
    const label=show?.text ?? this.title;
    const open=animate ? easeOut((t-170)/320)*unit((revealMs-t)/220) : 1;
    const fullWidth=this.until ? Math.min(184,g.measureText(label).width) : 0;
    const width=fullWidth*open;
    const x=modeX, y=modeY, w=width ? 60+width : 48;
    this.right = Math.max(x+39,x-24+w);
    if (animate) {
      const wave = Math.sin(Math.PI*unit(t/1150))**2;
      light(g,x,y,49,ink,.75*wave);
      g.globalAlpha=1;
      g.shadowBlur=12+16*wave;
      g.shadowColor=reveals[show.kind].light;
    }
    g.fillStyle = this.press ? '#25394c' : show ? '#14253b' : '#101d2af5';
    g.strokeStyle = show ? ink : ink+'52';
    g.lineWidth = 1.5;
    g.beginPath(); g.roundRect(x-24,y-24,w,48,24); g.fill(); g.stroke();
    g.fillStyle = g.strokeStyle = ink;
    g.lineWidth = 3;
    g.lineJoin = 'round';
    if (animate) {
      g.save();
      g.translate(x,y);
      const scale=1+.32*Math.sin(Math.PI*unit(t/540))+.16*Math.sin(Math.PI*unit((t-800)/580));
      g.scale(scale,scale); g.rotate(.32*Math.sin(t*.006)*unit((1700-t)/600));
      g.translate(-x,-y);
    }
    if (standard) sparkle(g,x,y,14,true);
    else {
      sparkle(g,x-3,y+2,15,false);
      sparkle(g,x+10,y-10,6,false);
      sparkle(g,x+12,y+9,4,false);
    }
    if (animate) { g.restore(); g.shadowBlur=0; }
    if (width) {
      if (animate) {
        g.beginPath(); g.rect(x+21,y-20,width,40); g.clip();
        g.globalAlpha=unit(open*2);
      }
      g.textAlign = 'left'; g.textBaseline = 'middle';
      g.fillText(label,x+21,y,fullWidth);
    }
    g.restore();
  }
}
