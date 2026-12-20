// The work clock the Mac window's desktop keys keep time to.

// The board's pace applies to work alone (firmware/src/render/tags.h).
export const workPace = count => count >= 4 ? 1.6 : count >= 2 ? 1.25 : 1;
// Offset both hands and sound. Neighbouring sessions should not all
// strike within the same 30 ms frame of the 340 ms paw rhythm.
export const workPhase = (row, clock) => clock + Math.abs(row.id) * 810;
