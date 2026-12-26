// The screen's bottom lane: the status strip, or the bubble while a `say`
// plays, as the device core decides it and a face draws it (Face::draw).
#pragma once
#include <cstdint>

#include "render/canvas.h"
#include "render/types.h"

namespace render {

// Screen bands on the 320×240 screen, in pixels: the lane at the bottom,
// whose lower part is the strip; the bubble takes the whole lane while a
// `say` plays, in the strip's place.
constexpr int kLaneTop = 192;   // the bottom lane: the bubble's
constexpr int kStripTop = 204;  // the status strip, the bottom 36 px

// An agent's pip kind (Strip::pipKind, Drawer::Row::kind, the wire's
// `pips` and `list`): 'w' working, 'c' working and holding a card, 'i'
// idle, 'n' 'q' 'p' needing your OK, an answer or a plan read, 'l' one of
// those you put off, so it waits still and asks no more, 'd' finished
// and 'f' failed and not seen yet, 's' stopped short: cut off, or only partly
// done, 'a' a chat reply waits.
inline bool pipKindKnown(char k) {
  switch (k) {
    case 'w':
    case 'c':
    case 'i':
    case 'n':
    case 'q':
    case 'p':
    case 'l':
    case 'd':
    case 'f':
    case 's':
    case 'a': return true;
    default: return false;
  }
}
// The kind as the board keeps it: anything it doesn't know is idle's.
inline char pipKindOf(char k) { return pipKindKnown(k) ? k : 'i'; }
inline bool pipAsks(char k) { return k == 'n' || k == 'q' || k == 'p'; }
inline bool pipWorks(char k) { return k == 'w' || k == 'c'; }
// What a request of this kind asks, as a pip's letter: 'n' for an OK or a
// kind it didn't say.
inline char pipAskOf(AttnKind k) { return k == AttnKind::kQuestion ? 'q' : k == AttnKind::kPlan ? 'p' : 'n'; }

struct Strip {
  // While something needs you (amber; null when nothing does): who, the
  // oldest waiting session, and how many more are waiting. Its thread's
  // name shows in the project's place when there is one.
  const char* agent = nullptr;
  const char* project = "";
  const char* name = "";
  int more = 0;
  // While the brain's finish plays, whose turn it was (null for none),
  // after a tick for a success, a cross for a failure, or dots for a
  // reply. Needs you's names win: the finish doesn't play then.
  const char* doneAgent = nullptr;
  const char* doneThread = "";
  Outcome doneOutcome = Outcome::kNone;
  int busy = 0;     // sessions working (grey; hidden at zero)
  int idle = 0;     // sessions idle, waiting for your next prompt: a parcel each for BOOT (hidden at zero)
  int helpers = 0;  // helpers at work (hidden at zero)
  // The working agent's to-do list, as "3/7" after the other counts
  // (hidden with no list).
  int todoDone = 0, todoTotal = 0;
  bool noApp = false;
  // Boop and what it's at alone, with nothing said over or under it: no
  // top line, no lane, no agent's light. For a window that says all that
  // itself (Device::bare); a board never is.
  bool bare = false;
  // How strongly the lane draws it, 0 … 1000: it fades in as it comes and
  // out as it goes (Behaviour::strip).
  int opacity = 1000;
  // What the agent that needs you asks of you, while `agent` is set: 'n'
  // your OK, 'q' a question, 'p' a plan to read; 0 for nothing.
  char attnKind = 0;
  // The agents (`state.pips`), one or more with any agent, also while one
  // needs you, the front (watched) one among them: a pip each, by its kind
  // ('w' working, 'c' holding a card, 'i' idle, 'n' 'q' 'p' needing you as
  // attnKind says, 'd' finished, 'f' failed and 's' stopped short and not seen
  // yet, 'a' a chat reply waits), its lane's slot (-1 for none), its short name (""
  // for the front one) and the Mac's number for it (what a tap on it
  // sends back); which one is the front one, and its name.
  static constexpr int kPips = 6;
  int pipCount = 0;
  char pipKind[kPips] = {};
  int8_t pipSlot[kPips] = {};
  const char* pipName[kPips] = {};  // never null for i < pipCount
  uint32_t pipId[kPips] = {};
  int total = 0;  // every agent the Mac knows, at least pipCount
  int watch = -1;
  // The pip whose turn just finished, marked in the row with the XP it
  // earned, or -1: the face's own to set (DoneShow::inRow).
  int wonPip = -1, wonXp = 0;
  const char* who = "";
  // Today's turns and XP, for the line under an empty stage; -1 when the
  // Mac sent none (it sends them only with no agent). Both 0 is nothing to say.
  int todayTurns = -1, todayXp = -1;
  bool showsToday() const { return todayTurns > 0 || todayXp > 0; }
  // Anything to show; with nothing, the strip is bare glass.
  bool shows() const {
    return agent || doneAgent || busy > 0 || idle > 0 || helpers > 0 || todoTotal > 0 || noApp || pipCount >= 1 ||
           showsToday();
  }
};

}  // namespace render
