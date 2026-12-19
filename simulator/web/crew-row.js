// The Mac's automatic view. Each thread owns a colour and its own place
// in the queue, regardless of its current name or position in the snapshot.
const palette = ['#57acff','#ff85ad','#3edabc','#b190ff','#ff9554','#98db67','#6ed6ff','#f77ff0','#8e9cff',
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

  frame(desks, shot, now, reduced, down) {
    this.update(desks.rows);
    const find = id => this.order.find(r => r.id === id);
    let choice = find(desks.pinned ?? this.center) ?? this.order[0];
    if (!choice) return;
    if (desks.pinned == null && !down && now >= this.hold) {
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
    if (this.center !== choice.id || this.shown !== choice.id) this.reveal(choice.id);
    this.center = desks.focus = choice.id;
    // Keep the hit map still through a touch. If a session disappears
    // before release its ID will fail the roster check.
    if (down?.row === this && this.slots) return choice;
    const rows = this.visible;
    const step = Math.min(110, (this.order.length>perPage ? 410 : 438)/rows.length);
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
    if (y<52) {
      if (preview) return 'exit';
      if (this.badge && x >= this.badge) return 'wait';
      return x>=this.left && x<=this.right ? 'open' : null;
    }
    if (y>=300) {
      if (this.order.length>perPage && (x<43 || x>459)) return x<43 ? 'prev' : 'next';
      const near = this.slots.reduce((a,b) => Math.abs(b.x-x) < Math.abs(a.x-x) ? b : a);
      return Math.abs(near.x-x) <= near.w/2 ? near.row.id : null;
    }
    if (y>=256) return null;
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

// Colour only the blue component of the gel, keeping shadows, neutral
// highlights, the LCD lettering and the yellow alert symbols intact.
// This works in WKWebView without Canvas filter support.
export function tintBlue(data, tint) {
  if (tint === palette[0]) return;
  const hex = parseInt(tint.slice(1),16);
  const red = (hex>>16)/255, green = ((hex>>8)&255)/255, blue = (hex&255)/255;
  for (let i=0;i<data.length;i+=4) {
    const r=data[i], g=data[i+1], b=data[i+2];
    if (b<=g || g<=r || b-r<8) continue;
    const amount = Math.min(b, (b-r)*1.52, (b-g)*4);
    data[i] = b + (red-1)*amount;
    data[i+1] = b + (green-1)*amount;
    data[i+2] = b + (blue-1)*amount;
  }
}

export class GelColors {
  // One live work surface. Thumbnails share a small cache of cropped poses.
  frames = new Map();
  live(frame, tint) {
    if (tint === palette[0]) return frame;
    const {width,height}=frame;
    if (!this.copy || this.copy.width!==width || this.copy.height!==height)
      this.copy = new ImageData(width,height);
    this.copy.data.set(frame.data);
    tintBlue(this.copy.data,tint);
    return this.copy;
  }
  pose(art,index,cell,tint) {
    const key = [art.src,index,tint].join('/');
    if (this.frames.has(key)) return this.frames.get(key);
    const {width,height,columns}=cell;
    const c = document.createElement('canvas');
    c.width=width; c.height=height;
    const ctx=c.getContext('2d',{willReadFrequently:true});
    ctx.drawImage(art,index%columns*width,Math.floor(index/columns)*height,width,height,0,0,width,height);
    const pixels=ctx.getImageData(0,0,width,height);
    tintBlue(pixels.data,tint);
    ctx.putImageData(pixels,0,0);
    if (this.frames.size>=96) this.frames.delete(this.frames.keys().next().value);
    this.frames.set(key,c);
    return c;
  }
}
