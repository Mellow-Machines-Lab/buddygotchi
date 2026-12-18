// The Mac window and the build-time recorder use the same coordinates.
// A work sheet contains one resting face. Only the current sheet and
// the shared sheet for one-off moves need to be decoded at once.
export const cell = { width: 176, height: 108, columns: 22 };
export const acts = ['tool_use', 'analyzing', 'terminal', 'waiting'];
export const chats = ['chat_lean', 'chat_wondering', 'chat_waiting', 'chat_bored'];
export const tiers = ['tier1', 'tier2', 'tier3'];
export const rests = ['tea', 'stretch', 'look-around', 'melt', 'idle-proud'];
export const asks = { question: 'reply-tilt', approve: 'hopeful', plan: 'think-chin' };

// Work has three takes of 3.2, 3.7 and 4.2 seconds in the pack. Record
// each dealt take once and play all three, out of phase across desks.
function sheet() {
  let first = 0;
  return (count, period) => {
    const strip = { first, count, period };
    first += count;
    return strip;
  };
}
const work = sheet(), common = sheet();
export const workStrips = Object.fromEntries([
  ...acts.map(act => [act, work(111, 100)]),
  ...tiers.map((tier, i) => [tier, work([32, 40, 52][i], 100)]),
  ...chats.map(act => [act, work(32, 120)]),
]);
export const stills = { failed: common(1), stopped: common(1), tea: common(1) };
// Record the first gesture and its follow-up at 3.4 s, then the one
// reminder at 20 s. Only approval needs the faster knock cadence.
export const openings = { approve: common(100, 60), question: common(58, 100), plan: common(66, 100) };
export const reminders = { approve: common(101, 80), question: common(33, 100), plan: common(31, 100) };
export const holds = Object.fromEntries(Object.keys(asks).map(kind => [kind, common(18, 80)]));
export const wins = [32, 37, 42, 37].map(n => common(n, 100));
export const breaks = Object.fromEntries(rests.slice(1).map((name, i) =>
  [name, common([26, 32, 62, 37][i], 100)]));
// Just the recoil or lean, so the desk returns to its live activity promptly.
export const touches = { poked: common(16, 50), tap_spam: common(20, 50), stroke: common(24, 50) };
export const climbAt = 20000;

export function frameAt(strip, elapsed, loop = false) {
  const n = Math.floor(Math.max(0, elapsed) / (strip.period || 1));
  return strip.first + (loop ? n % strip.count : Math.min(n, strip.count - 1));
}

// The board's pace applies to work alone (firmware/src/render/tags.h).
export const workPace = count => count >= 4 ? 1.6 : count >= 2 ? 1.25 : 1;
// Offset both hands and sound. Neighbouring sessions should not all
// strike within the same 30 ms frame of the 340 ms paw rhythm.
export const workPhase = (row, clock) => clock + Math.abs(row.id) * 810;
export function workStrip(act, tier) {
  if (!Object.hasOwn(workStrips, act) || act === 'tool_use')
    return tiers.includes(tier) ? workStrips[tier] : workStrips.tool_use;
  return workStrips[act];
}

export function pose(row, now, reduced, { clock = now, tier, head = false } = {}) {
  const age = now - row.since;
  if (row.status === 'working') {
    const strip = workStrip(row.act, tier);
    return frameAt(strip, reduced ? 1200 : workPhase(row, clock), true);
  }
  if (row.status === 'waiting') {
    const kind = Object.hasOwn(holds, row.kind) ? row.kind : 'approve';
    const hold = holds[kind];
    if (reduced) return frameAt(hold, 1000);
    if (!head) return frameAt(hold, age);
    return age < climbAt ? frameAt(openings[kind], age) : frameAt(reminders[kind], age - climbAt);
  }
  if (row.status === 'done' && !reduced) {
    const win = wins[row.win ?? 0];
    if (age < winMs(row)) return frameAt(win, age);
    if (row.rest && row.rest !== 'tea') return frameAt(breaks[row.rest], age - winMs(row));
  }
  return (stills[row.status] ?? stills.tea).first;
}

// Let the last hiccup at 2480 ms land before its sign goes away.
export const winMs = row => row.win === 3 ? 3000 : 2200;
