// The behaviour state machine: what the Mac last said,
// the reaction and the `say` playing, taps in a row, needs you, and
// the light and backlight they imply. Pure C++ and a function of the device
// clock: every time-based change happens at an exact millisecond, so a
// frozen clock gives the same frames on the board and in the simulator.
// Device owns the I/O, and LinkKit's queue decides when a reaction from the
// Mac plays (linkkit/SPEC.md §4): Behaviour says whether one may (admit) and
// plays it (play), and reports when the one playing has stopped.
#pragma once
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>

#include "linkkit/clock.h"
#include "linkkit/limits.h"
#include "render/face.h"
#include "render/drawer.h"
#include "render/stream.h"
#include "render/rig/rig.h"
#include "render/screens.h"
#include "voice/player.h"

namespace app {

using linkkit::Rng;

// Copies `src` into a buffer of `n` bytes, cut to fit; null copies as "".
inline void copyStr(char* dst, size_t n, const char* src) {
  if (!n) return;
  if (!src) src = "";
  size_t count = 0;
  while (count < n - 1 && src[count]) ++count;
  while (count && (src[count] & 0xC0) == 0x80) --count;
  std::memmove(dst, src, count);
  dst[count] = 0;
}

// What you call the buddy, in bytes (`buddy`): names past a caption's width give way to "it".
constexpr size_t kBuddyBytes = 24;
// What the Mac last said, as the device parsed it.
struct Model {
  render::SceneState base = render::SceneState::kIdle;  // idle, working or asleep
  // What the agents are doing while working (`act`): that activity's
  // design shows in working's place. kWorking for none. Or, by the same
  // field, chat's stage: working with no agent at work yet, off the desk.
  render::SceneState act = render::SceneState::kWorking;
  render::Chat chat = render::Chat::kNone;
  render::Mood mood = render::kStartupMood;
  bool attn = false;
  char agent[12] = "";
  // Both show on the needs-you screen, three lines of 16.
  char project[48] = "";
  char name[48] = "";            // the thread's name; "" when the Mac sends none
  char buddy[kBuddyBytes] = "";  // what you call it, when that isn't the pack's name (`buddy`)
  int more = 0;
  uint32_t attnId = 0;                                  // the needs-you shown's number; 0 when the Mac sends none
  render::AttnKind attnKind = render::AttnKind::kNone;  // what it asks of you (`attn.kind`)
  int busy = 0;                                         // sessions working
  int idle = 0;                                         // sessions idle, waiting for your next prompt
  int helpers = 0;                                      // helpers working, over every session
  // The to-do list of the longest turn working that has one (`todo`),
  // done of total; 0 of 0 for none.
  int todoDone = 0, todoTotal = 0;
  // The card Boop holds (`card`): `on` with one, whose (`a`, its lane's
  // slot), its agent (`g`), a result's or a status's (`k`), its main thing
  // (`t`) and small line (`d`), its guess of the time run out (`o`), and
  // where it is among the cards (`at`).
  struct CardIn {
    bool on = false, result = false, over = false;
    int slot = render::CardShow::kNoSlot, index = 1, count = 1, step = 0, of = 0;
    char text[render::CardShow::kTextBytes] = "";
    char small[render::CardShow::kSmallBytes] = "";
    char agent[render::CardShow::kAgentBytes] = "";
    bool same(const CardIn& o) const {
      return on == o.on && result == o.result && over == o.over && slot == o.slot && index == o.index &&
             count == o.count && step == o.step && of == o.of && !std::strcmp(text, o.text) &&
             !std::strcmp(small, o.small) && !std::strcmp(agent, o.agent);
    }
  } card;
  // A live picture of the watched agent's work (`pic`), in place of a
  // status card: render::CardShow's picture fields.
  struct PicIn {
    char kind = 0;
    int slot = render::CardShow::kNoSlot, a = 0, b = 0, left = render::CardShow::kNoLeft, rows = 0;
    char agent[render::CardShow::kAgentBytes] = "";
    char step[28] = "";
    char file[render::CardShow::kRows][render::CardShow::kFileBytes] = {};
    int added[render::CardShow::kRows] = {}, removed[render::CardShow::kRows] = {};
  } pic;
  // A show (`show`): the agent's headline, whose it is (`a`, its lane's
  // slot; `g`, its agent) and its picture's blob (`b`, 0 for none yet),
  // which the device keeps (Device::blobRoom); or a scene's blob (`s`, 0
  // while it's on its way, when nothing shows yet) and the line under it
  // (`n`). It outranks the card and the live picture.
  struct ShowIn {
    bool on = false;
    int slot = render::CardShow::kNoSlot;
    bool scene = false;
    int32_t blob = 0;
    char next[render::CardShow::kHeadlineBytes] = "";
    char agent[render::CardShow::kAgentBytes] = "";
    char headline[render::CardShow::kHeadlineBytes] = "";
  } show;
  // Boop's energy (`energy`): the Mac's rule, which the face draws on its
  // lids and in its tempo (render::Energy).
  render::Energy energy = render::Energy::kNormal;
  // The agents (`pips`, `pipn`, `pipi`, `crewn`, `watch`, `who`):
  // render::Strip's. A name is at most Core.maxLabelBytes (12) and its end.
  int pipCount = 0;
  char pipKind[render::Strip::kPips] = {};
  int8_t pipSlot[render::Strip::kPips] = {};
  char pipName[render::Strip::kPips][13] = {};
  uint32_t pipId[render::Strip::kPips] = {};
  int total = 0;  // every agent the Mac knows: `crewn`, else pipCount
  int watch = -1;
  char who[32] = "";  // Core.maxWatchNameBytes, its end and a little room
  // Today's turns and XP (`today`), which the Mac sends only with no
  // agent; -1 when it doesn't.
  int todayTurns = -1, todayXp = -1;
  // 0–10; silent until the Mac's first state says otherwise, so a board
  // that restarts with the Mac asleep makes no sound the owner turned off.
  int vol = 0;
  // The buddy's colour (`color`), 0 to 7, 0 the face's own: the person's
  // pick in Settings.
  int color = 0;
  // The tags on now (`when`, render/tags.h): the part of the day, an
  // occasion, how busy the agents are. The face shows only the designs
  // whose tags are all on, and picks each look's variation itself.
  uint32_t when = 0;
  // The way to your pointer while it moves (`ptr`, `[x, y]` or `[x, y, 1]`):
  // each of x (right) and y (down) in -10 … 10, and whether it's at the
  // edge of the screen nearest the board. `on` only while the Mac sends it.
  struct PointerIn {
    bool on = false, near = false;
    int8_t x = 0, y = 0;
    bool same(const PointerIn& o) const { return on == o.on && near == o.near && x == o.x && y == o.y; }
  } pointer;
  // The work stream's lanes (`calls`, render/stream.h), while the agents
  // work and nothing needs you.
  render::Stream::Lane lanes[render::Stream::kLanes];
  int laneCount = 0;
  // The work act it plays out (`wact`, render/stream.h), by the Mac's word.
  render::Stream::ActIn workAct;
  // The agents' drawer's rows (`list`, render/drawer.h), which the Mac
  // sends while the board says it's open, and the sessions before them
  // (`skip`) and after (`unlisted`); `listed` when the state had a list at
  // all.
  render::Drawer::Row list[render::Drawer::kRows];
  int listCount = 0, listSkip = 0, unlisted = 0;
  bool listed = false;
  // The look while nothing needs you: what the agents are doing while
  // they work, resting's off the desk while they only chat, else the base.
  render::SceneState look() const {
    if (base != render::SceneState::kWorking) return base;
    return chat != render::Chat::kNone ? render::SceneState::kIdle : act;
  }
};
// `base` by name: working or asleep, and idle for anything else.
render::SceneState baseFromName(const char* name);
// `act` by name: planning, terminal, tool_use, searching, analyzing,
// testing, delegating or waiting, and kWorking for anything else. The Mac
// sends four (its `Act`): tool_use, analyzing, terminal and waiting; or
// chat's stage (render::chatFromName), which is kWorking here.
render::SceneState actFromName(const char* name);

// What cut a reaction short (`ended`): a tap (its poke, or push-to-talk's
// listening) or "needs you" starting. Each is the `why` of a `cut`. A
// newer reaction and dbg.reset need none here: the kit has already ended
// the one playing when it starts the next or resets its queue.
enum class CutBy : uint8_t { kNone, kTap, kNeedsYou, kMicOn, kFaceDown };
const char* cutByName(CutBy c);  // null for kNone

// The reaction from the Mac that last played, once no part of it plays any
// more, for Device to hand to the kit: done, or cut by `by`. Every reaction
// plays as soon as the queue starts it, so it's the one the kit has
// playing, unless the kit has ended it already, and then the kit ignores it.
struct PlayedOut {
  uint32_t key = 0;
  CutBy by = CutBy::kNone;
};

// A reaction's sign (`sign`): at most kSignGlyphs glyphs of the board's
// fonts, cut with "…" past them (render::foldText), in kSignBytes.
constexpr int kSignGlyphs = 18;
// Why it plays, on a line of its own in smaller letters.
constexpr int kReasonGlyphs = 27;
constexpr size_t kReasonBytes = 3 * kReasonGlyphs + 1;
constexpr size_t kSignBytes = 2 * kSignGlyphs + 1;
// A low sign's (`low`, render/gel/low_sign.h): the Mac sends at most this many,
// bytes of NFC UTF-8. A face that holds none cuts it as any other sign.
constexpr int kLowGlyphs = 50;
// A card's main thing and its small line (`card.t`, `card.d`), in glyphs:
// the Mac's limits (Card.textMost, detailMost).
constexpr int kCardGlyphs = 24, kCardSmallGlyphs = 28;
constexpr size_t kSignTextBytes = kLowGlyphs + 1 > kSignBytes ? kLowGlyphs + 1 : kSignBytes;

// An invite's skit (`invite.skit`), sent back as it came, and its label
// (`invite.label`), the word by the glow, cut to half the lane.
constexpr size_t kSkitBytes = 16;
constexpr int kInviteLabelGlyphs = 10;  // "pick me up"
constexpr size_t kInviteLabelBytes = 2 * kInviteLabelGlyphs + 1;
// An invite as Device parsed it (`invite`): its skit, pose, the touch it
// takes (a tap, a stroke, or a lift), how many of them it takes before it
// pays off (`times`: the grumpy back shrugs the first off), its payoff, its
// label ("" for the glow alone), how long it waits and the XP it shows. pose kNone for none: one with a
// pose, touch or payoff the board doesn't know is none.
struct InviteIn {
  char skit[kSkitBytes] = "";
  render::InvitePose pose = render::InvitePose::kNone;
  render::InviteTouch touch = render::InviteTouch::kTap;
  uint8_t times = 1;
  render::InvitePayoff payoff = render::InvitePayoff::kNone;
  char label[kInviteLabelBytes] = "";
  uint32_t waitMs = 4000;
  int xp = 0;
  int say = -1;  // the take it says at the payoff, in its sound's place (`say`); -1 for the sound
};
// How an invite ended (`ev invite`): `did` answered, missed, late or cut,
// its skit and touch, and how long after its pose began.
struct InviteEnd {
  const char* did = nullptr;
  char skit[kSkitBytes] = "";
  render::InviteTouch touch = render::InviteTouch::kTap;
  uint32_t ms = 0;
  bool injected = false;
};
// A reply's name (`reply`), with room for the longest, "nod-relieved".
constexpr size_t kReplyBytes = 16;
static_assert(sizeof("nod-relieved") <= kReplyBytes, "a reply's name fits whole");
// A finished turn's thread (`who.thread`), as long as the Mac sends it, with
// room for what the fonts fold it from.
constexpr size_t kThreadBytes = 52;

// A reaction from the Mac as Device parsed its args, already
// held in range: the do's name as an animation (none for `react`), a
// `say`, a face, a sign. With no anim, only the `say`, the face or the
// sign.
struct ReactionIn {
  render::SceneState anim = render::SceneState::kNone;  // a reaction's (render::isMoment)
  // It had a `say` field: the reply `listening` waits for, even with no
  // take. `stop_listening` is empty: it ends `listening` and does nothing
  // else.
  bool said = false;
  bool empty = false;
  int take = -1;        // the `say`: its first take's handle (voice/player.h), -1 for none
  int then = -1;        // and its second's, -1 for none
  uint32_t attnId = 0;  // a spoken nudge belongs only to this request, never a reply to the mic
  // The expression: this mood's version of the look while the reaction
  // plays. Only a known mood sets it.
  bool expr = false;
  render::Mood mood = render::kStartupMood;
  // The animation's variation, from 0, as Behaviour::pick chose it.
  uint8_t variant = 0;
  // A finish's outcome; with no animation, a face for a finished turn's.
  render::Outcome outcome = render::Outcome::kNone;
  // 1–Behaviour::kMaxLoops: with an animation, how many
  // times its design plays; with an expression and no animation, how many
  // loops of the design it's drawn in the face holds.
  int loops = 1;
  // The finished turn it's about (`who`), with a finish (task_complete or
  // reply_ready) or with no animation: named in the strip and marked on
  // the face while it plays (Behaviour::done). Null for none.
  const char* whoAgent = nullptr;
  const char* whoThread = nullptr;
  // The kit's key for the reaction (linkkit::Do::key), 0 for none: its parts
  // carry it, and its end comes back as a PlayedOut with it.
  uint32_t key = 0;
  // The Mac's id for it, 0 for none: a tap on its finish names it.
  uint32_t id = 0;
  // The words the buddy holds up on a sign while it plays, "" for none.
  char sign[kSignTextBytes] = "";
  // Held low (`low`): in the lane, the face clear, once its words end.
  bool low = false;
  // On a finish: under the turn's name on its card, not in its place.
  bool after = false;
  // On another agent's finish (`row`): the row marks it, no card goes up.
  bool inRow = false;
  // A celebration's words held low in gold (`gold`: "level 13!"), the rim
  // glowing gold, beside or without the sign: "" for none. A face that
  // holds nothing low shows them as its sign when it has none.
  char gold[kSignTextBytes] = "";
  // What the gold's words have before them (`mark`).
  render::GoldMark goldMark = render::GoldMark::kStar;
  // The XP its moment earned (`xp`): a finish's, or a low sign's, shows it
  // as "+5 XP". 0 for none.
  int xp = 0;
  // A greeting (`greeting`): the first moment of your day. Its sign waits
  // until its words end, and the work stream waits until it's over.
  bool greeting = false;
  // Why it plays, in a few words (`reason`: "away 12 h", "stroked"): the
  // lane shows it while it plays and no `say` fills the lane. "" for none.
  char reason[kReasonBytes] = "";
  // With an expression, the Mac's reply to what you said (`reply`): the
  // face plays its pack's clip for it as the expression starts. "" for none.
  char reply[kReplyBytes] = "";
  // Or a clip of the pack's by the same name (`clip`), with none of a
  // reply's rights over needs you.
  char clip[kReplyBytes] = "";
  // It asks for the agents' drawer (`show` "drawer"), the rest of its
  // answer: Device opens it once the sign has been read.
  bool showDrawer = false;
  // It asks for one touch once the rest of it has played (`invite`).
  InviteIn invite;
};

class Behaviour {
 public:
  Behaviour() : face_(render::makeFace()) {}
  explicit Behaviour(std::unique_ptr<render::Face> face) : face_(std::move(face)) {}
  render::Face& face() { return *face_; }
  const render::Face& face() const { return *face_; }
  // Timings. No app after the kit's host-gone window
  // (linkkit/SPEC.md §5) with no `state`, on the device clock, which a
  // tool can freeze and step.
  static constexpr uint32_t kNoAppMs = linkkit::kHostGoneMs;
  // Alone, the time it stays awake after the Mac went quiet or after a touch.
  static constexpr uint32_t kAloneSleepMs = 5 * 60 * 1000;
  static constexpr uint32_t kBubbleReadMs = 1200;  // the text stays up after the take
  static constexpr uint32_t kPressEaseMs = 60;     // a press draws at once this long
  static constexpr int kPressPx = 2;               // a press dips the face this far
  static constexpr uint32_t kBacklightEaseMs = 150;
  static constexpr int kMaxLoops = 6;  // a reaction's `loops`
  // Push-to-talk: `listening` shows for at most kListenMs
  // of talking, then waits at most kReplyWaitMs for the reply; the
  // release shortens the wait to kReplyWaitMs from then.
  static constexpr uint32_t kListenMs = 30000;
  static constexpr uint32_t kReplyWaitMs = 8000;
  // Taps in a row: a tap within kTapRunMs of the last
  // one is another in the run, and from the kTapSpamFrom-th on each plays
  // tap_spam instead of poked. The Mac counts pokes by the same numbers,
  // TranscriptView.inARowMs (3000) and answersRunFrom (3): change them
  // together.
  static constexpr uint32_t kTapRunMs = 3000;
  static constexpr int kTapSpamFrom = 3;
  // A reaction's sign shows from its start for as long as any part of it
  // plays, and at least this long, to be read.
  static constexpr uint32_t kSignMinMs = 2500;
  // A low sign, twice as long a line, as long again.
  static constexpr uint32_t kLowSignMinMs = 5000;
  // The finished turn the brain's reaction names (its `who`) stays named,
  // and marked on the face, this long after the reaction plays out and at
  // least until its card has been up kLowSignMinMs, and a tap still opens
  // its thread, unless another animation, another reaction or a needs-you
  // comes first. One taken down early by anything but a needs-you leaves in
  // kDoneLeaveMs.
  static constexpr uint32_t kFinishLingerMs = 800;
  // Its card is up at most this long, however long the reaction goes on.
  static constexpr uint32_t kFinishCardMs = 6000;
  // A face that holds up the name lifts it as the reaction's words end, at
  // once with none, and this long in at the latest, even if the cheer or
  // the words go on.
  static constexpr uint32_t kFinishSignByMs = 3000;
  static constexpr uint32_t kDoneLeaveMs = 400;

  void reset(uint32_t t, Rng& rng);
  // At power-on no Mac has spoken: "no app" from the start, until the
  // first state, rather than a face for kNoAppMs.
  void startWithNoApp() {
    change(modelT_, [&] { stale_ = true, aloneFrom_ = modelT_; });
  }

  // Messages from the Mac, at time t.
  void onState(const Model& m, uint32_t t);
  // Only a live request can sound a reminder or a spoken nudge.
  const char* nudgeBlock(uint32_t id, uint32_t t) const;
  // Whether a reaction may play at t (the kit's refuse): null when some part
  // of it would, else why not: "no_app", "listening", "needs_you",
  // "not_listening" (stop_listening with nothing to stop) or "nothing". A
  // reply (a `say`, or stop_listening) ends listening first, whether or
  // not any of it then plays.
  const char* admit(const ReactionIn& m, uint32_t t);
  // Plays a reaction admitted at t. True when its `say` will play. While
  // something needs you only the current request's own nudge can speak.
  bool play(const ReactionIn& m, uint32_t t);
  // Which variation (from 0) of animation `a` to play in `mood`: `wanted`
  // (from 1, 0 for none) when it's one of those for the reaction's outcome,
  // else one of those at random, never the one shown last. A finish's
  // `loops` may size it (the face's).
  uint8_t pick(render::SceneState a, render::Mood mood, int wanted, render::Outcome o, Rng& rng, int loops = 1) const;

  // Inputs, already recognised as gestures.
  void pressDown(uint32_t t);  // visible feedback at once
  void pressUp();
  // BOOT, or a tap on the body: what it did, "poked" or "tap_spam", or
  // "dip" when it only dipped the face.
  const char* tap(uint32_t t, Rng& rng);
  // BOOT: while something needs you or an agent sits idle, it hands you
  // the next one on the Mac ("handoff"), and the board plays its hand-off
  // but over the needs-you screen, which stays; else it's a tap.
  const char* press(uint32_t t, Rng& rng);
  // The board's own reaction to a gesture: gesture's variation for it,
  // unless the face is held, or the brain's finish names whose turn it was
  // (the tap that opens it would find it gone): only BOOT's hand-off, which
  // hands it over, takes that down. While an agent needs you only the body
  // feels it (Face::felt).
  void gesture(render::Gesture g, uint32_t t);
  // Laid face down: do not disturb. Every reaction but listening is
  // refused ("facedown") and the screen dims; needs you still shows.
  void setFaceDown(bool down, uint32_t t);
  bool faceDown() const { return faceDown_; }
  // Something needs you, with the Mac here to answer it, or `listening`
  // waits for the reply: a tap or another animation doesn't take the face
  // over, and a touch is a tap, never a gesture.
  bool held(uint32_t t) const;
  void greetingSignCut(CutBy by, uint32_t t);
  // Whether `in`'s face and sign are held at t: as held, but a reply to
  // what you said shows over needs you.
  bool heldFrom(const ReactionIn& in, uint32_t t) const;
  // The id of the brain's reaction naming whose turn it was at t, as it
  // plays or lingers after, which a tap opens on the Mac instead of
  // poking; 0 for none.
  uint32_t finishShown(uint32_t t) const;
  // Push-to-talk: BOOT held (talk_on) and let go, or capped (talk_off).
  void talkOn(uint32_t t, Rng& rng);
  void talkOff(uint32_t t);
  // dbg.light: holds the backlight until the next state.
  void overrideBacklight(uint8_t level) { blOverride_ = true, blSet_ = level; }

  // Moves to time t, handling every time-based change on the way at its
  // exact millisecond (a reaction or `say` ends, a blink, the no-app timeout).
  void advance(uint32_t t, Rng& rng);

  // Queries at t (after advance).
  // The look: resting or asleep with no app, kNeedsYou, or what the Mac says (Model::look).
  render::SceneState look(uint32_t t) const;
  // The face at t: its design, the design's clock, and what the device
  // adds on top (render/face.h).
  render::SceneShow show(uint32_t t) const;
  // The Mac's speech playing as it comes (voice/stream.h) is loud: the
  // mouth opens as for a take's loud frames.
  void streamMouth(bool open) { streamMouth_ = open; }
  // How long the face's design has been playing at t, counting on past its
  // loops: show()'s clock before it wraps an animation's or holds needs
  // you's pose. It starts over only with a new look or a new animation.
  uint32_t designMs(uint32_t t) const { return face_->designMs(t); }
  // A press has just come in: feedback the redraw cap mustn't hold back.
  bool pressEasing(uint32_t t) const;
  bool noApp(uint32_t t) const;
  // No app, asleep, and no plug: Boop was asleep when the Mac went quiet and
  // nobody has touched the board since, or it fell asleep alone.
  bool sleepsOn(uint32_t t) const;
  bool plugShows(uint32_t t) const { return noApp(t) && !sleepsOn(t); }
  uint8_t backlight(uint32_t t) const;
  // The lane's strip at t, at its opacity: easing in over the rig's fade
  // (render::rig::Ramp) from when it came and out from when it went, still
  // showing what it last showed, so how often frames are drawn doesn't
  // change one. While it shows, what it shows changes at once.
  render::Strip strip(uint32_t t) const;
  void bare(bool on) { bare_ = on; }
  bool bare() const { return bare_; }
  // The card to hold at t: the Mac's, while nothing above Doing has the
  // screen (needs you, listening, a Moment or its sign, face down, no Mac).
  render::CardShow cardShow(uint32_t t) const;
  // The `say`'s text in the bubble, or null: from the `say`'s start, which
  // can wait for its animation's voice window, to its bubble's end.
  const char* bubble(uint32_t t) const;
  // The same, as the screen draws it: null while the line's own sign is up,
  // which is what the take was said for.
  const char* words(uint32_t t) const;
  // The caption under the bubble at t, or null: the reaction's reason, the
  // app's narration of why, for as long as its sign would show, under the
  // same rules (none with no app, nor while something needs you unless
  // it's a reply to what you said). It shows with the bubble or alone,
  // never as one.
  const char* caption(uint32_t t) const;
  // A `do` that is only a reason: nothing plays and nothing already up is
  // taken down (a falling asleep's, a mood's that moved). It waits for no one.
  static bool noteOnly(const ReactionIn& in);
  // Whether a reaction is a line and no more: a face, words held low and
  // maybe a take under them. It goes over an invite, which holds its pose.
  static bool isLine(const ReactionIn& in);
  void note(const char* text, uint32_t t);
  // A touch the board answered itself says why itself, on a face that does
  // (Face::captionsTouches), as the Mac hasn't heard of it yet. A reason in
  // the same words from the Mac within kOwnReasonMs doesn't show twice: it
  // carries on the one still up, and with that gone it shows nothing.
  static constexpr uint32_t kOwnReasonMs = 10000;
  void touchCaption(const char* gesture, uint32_t t);
  // The invite (InviteIn): once no other part of its reaction plays, the
  // pose, waiting the invite's time for a touch of its kind, then the payoff
  // or a shrug, and only then is its reaction played out. After a miss the
  // ask is held: Boop goes back to what it was doing and keeps it out,
  // small, and a touch of its kind still pays off, late. It's held for
  // kHeldMs at most, so it never hangs over what comes after, and taken
  // back sooner by the next turn, a new invite, a call or sleep; while
  // something needs you, it listens or it lies face down the held ask waits
  // unseen.
  // Needs you, face down and listening cut it, and so does a newer reaction
  // (dropInvite), before its answer; a payoff or a shrug they only stop.
  static constexpr uint32_t kHeldMs = 2 * 60000;
  // A touch, a tap, a stroke or a lift, at t: true when it's the invite's,
  // which answers it (or, after a miss, pays off late): it plays nothing
  // else and goes to the Mac as no touch. A tap where it asks for a stroke
  // is a pat, and pets it as a stroke does. One that takes more touches
  // than one (`times`) shrugs each but the last off: its pose plays again
  // from its start, and its wait starts again. Its end waits in
  // takeInviteEnd.
  bool inviteTouch(render::InviteTouch touch, uint32_t t, bool injected);
  // A newer reaction is about to play: the invite before its answer is
  // cut, its end before the kit ends its reaction; an ask held after a
  // miss stays.
  void dropInvite(uint32_t t);
  // Whether the reaction `key` has an invite still to play out: it never
  // rests, as its pose and payoff are its point.
  bool invites(uint32_t key) const;
  // The reaction whose pose waits for your touch now, 0 for none.
  uint32_t posing() const;
  // The invite as the face draws it at t (render::InviteShow), and how it
  // stands, by name, for dbg.state: "ahead" (its reaction still plays),
  // "pose", "payoff", "shrug", "held" (after a miss) or "late"; null for
  // none. `poseMs` is how long since its pose began.
  render::InviteShow inviteShow(uint32_t t) const;
  const char* inviteStage(uint32_t t, uint32_t& poseMs) const;
  // How the invite ended, each once, in order, before its reaction's PlayedOut.
  bool takeInviteEnd(InviteEnd& e);
  // The sign a reaction holds up, while it shows, and for the rig's fade
  // after it goes (a reaction's end, a tap's, being put face down), fading
  // out: no text with no app or while something needs you, which take it
  // down at once.
  render::SignShow sign(uint32_t t) const;
  // The finished turn the brain's reaction is about, while it plays,
  // lingers after and leaves (render::DoneShow): none with no app or while
  // something needs you.
  render::DoneShow done(uint32_t t) const;
  // Whether a sign is up, not fading.
  bool signUp(uint32_t t) const { return signOn(t) && !noApp(t) && !model_.attn; }
  // Whether a sign is up, or waits for a greeting's words to end.
  bool signPending(uint32_t t) const { return signDue(t) && !noApp(t) && !model_.attn; }
  // A greeting plays: the work stream waits for it.
  bool greetingOn(uint32_t t) const { return greetKey_ && holds(greetKey_, t); }
  // When the sign shown last goes.
  uint32_t signEnd() const { return sign_.at + sign_.ms; }
  // A `say` has arrived that waits for its animation's voice window:
  // it starts later, if nothing replaces it first.
  bool sayAhead(uint32_t t) const;
  // The animation playing (kNone for none) and ms left, and its variation.
  render::SceneState reaction(uint32_t t, uint32_t& left) const;
  uint8_t reactionVariant() const { return reaction_.variant; }
  bool speaking(uint32_t t) const;
  // The expression the face borrows while its reaction plays:
  // true, with its mood, until the reaction ends or another replaces it.
  bool expression(uint32_t t, render::Mood& mood) const;
  // The `say`'s takes, while it plays or waits to (-1 for none).
  int take() const { return say_.take; }
  int then() const { return say_.then; }
  // Counts reactions and `say`s started, local ones included, so a `say`
  // can tell it was replaced.
  uint32_t reactionSeq() const { return reactionSeq_; }
  // The reaction that last played, once no part of it plays any more,
  // exactly once; false when there's none. Device takes it after every
  // message, hook and tick.
  bool takePlayedOut(PlayedOut& p);
  // The first instant after `from`, at most `to`, at which a part ends
  // (an animation, a `say` with its bubble, a borrowed face, a sign); false
  // for none.
  bool nextEnd(uint32_t from, uint32_t to, uint32_t& at) const;
  // When the `say`'s bubble goes, from its start at its voice window.
  uint32_t sayEnd() const { return say_.at + say_.ms; }
  // A blink, Boop's idle life, is showing.
  bool blinking(uint32_t t) const { return face_->blinking(t); }
  // When needs you's performance, with its knocks and ding, last started
  // for a new needs-you; false before any.
  bool alerted(uint32_t& at) const {
    at = alertAt_;
    return alerted_;
  }
  // How many new needs-yous have come since the last reset.
  uint32_t alerts() const { return alerts_; }
  const Model& model() const { return model_; }
  // The work stream (render/stream.h): the lanes each `state` says, and
  // the word a `call` brings forward, which plays at once while the
  // agents work and nothing needs you.
  const render::Stream& stream() const { return stream_; }
  bool callShows(uint32_t t) const { return stream_.accepts(t) && !model_.attn && !noApp(t) && !greetingOn(t); }
  void call(const char* word, uint8_t slot, render::CallStyle style, uint32_t t) {
    stream_.startCall(word, slot, style, t);
  }
  // The variation the look shows, from 0: the Mac's, until the variations
  // rotate.
  uint8_t lookVariant() const { return face_->lookVariant(); }
  // Taps in the run so far: 0 before any.
  int taps() const { return taps_; }

 private:
  bool streamMouth_ = false;
  // Each part of a reaction (the animation, the `say`, the expression)
  // carries its reaction's key, 0 for the device's own.
  struct Reaction {
    render::SceneState anim = render::SceneState::kNone;
    uint8_t variant = 0;
    uint32_t at = 0, ms = 0;
    // Its design's loops; held longer for its `say`, it rests on its last
    // frame.
    uint32_t playMs = 0;
    uint32_t key = 0;
    int loops = 1;
    render::Outcome requestedOutcome = render::Outcome::kNone;
    uint32_t id = 0;                                   // the Mac's, which a tap on the finish names
    render::Outcome outcome = render::Outcome::kNone;  // what its design is for: a finish's result
  };
  // The finished turn a brain reaction names (its `who`): a finish
  // (task_complete or reply_ready), or a reaction with no animation. It
  // shows while any part of its reaction (`key`) plays; once none does, it
  // lingers kFinishLingerMs, ending at `endAt` + `endMs`. Taken down early,
  // it's no longer named (the strip, a tap) and leaves in kDoneLeaveMs.
  struct Done {
    char agent[12] = "";  // empty for none
    char thread[kThreadBytes] = "";
    render::Outcome outcome = render::Outcome::kNone;  // its finish's result; kNone for a reply or a face
    uint32_t id = 0, key = 0, at = 0;
    bool ending = false, named = true;
    uint32_t endAt = 0, endMs = 0;
    int xp = 0;           // what its turn earned, for its sign
    bool whole = false;   // it plays as an animation, not a face alone
    bool signUp = false;  // the face's sign is up, since signAt (kFinishSignByMs)
    uint32_t signAt = 0;
    // Its reaction holds up a low sign of its own (the pack's aside): that
    // stands in for the name's. Once it's over the finish goes in
    // kDoneLeaveMs.
    bool ownSign = false;
    char note[kSignTextBytes] = "";  // under the name on its card (`after`)
    bool inRow = false;              // the row marks it, with no card
  };
  // A `say`: its one or two takes, the bubble with their text, and the
  // mouth following their loudness. It plays over whatever face is showing,
  // from `at`, which with an animation is its design's voice window.
  struct Say {
    int take = -1;  // -1: no `say`
    int then = -1;
    char text[2 * voice::kTextMax] = "";  // the bubble's: the takes' words
    uint32_t at = 0, ms = 0;
    uint32_t speakMs = 0;  // the takes play this long, the gap included
    uint32_t key = 0;
    uint32_t attnId = 0;  // stop this nudge when its request leaves the screen
  };
  // A sign: its words from `at` for `ms`, for its reaction (`key`).
  struct Sign {
    char text[kSignTextBytes] = "";
    uint32_t at = 0, ms = 0;
    uint32_t key = 0;
    bool reply = false;                               // a reply's to what you said: it shows over needs you
    bool low = false;                                 // held low, in the lane
    int xp = 0;                                       // a low one's XP, "+5 XP" on it
    render::GoldMark mark = render::GoldMark::kStar;  // a gold one's mark
    // One that came while the work act of this kind said it failed: it
    // goes once that act passes.
    render::ActKind failed = render::ActKind::kNone;
  };
  using Source = render::FaceSource;

  // An animation plays `loops` times in `mood`'s design (listening until
  // the reply), cutting the one playing, by `by`, but not the `say` or
  // expression; a finish for `outcome`. kNone for a newer reaction: the kit
  // ended the one it replaces.
  void playAnim(render::SceneState a, uint32_t t, CutBy by, int loops, render::Mood mood, uint8_t variant,
                render::Outcome outcome = render::Outcome::kNone);
  // The `say` and the expression end, the `say` cut short by `by`: a new
  // reaction's animation, or listening, replaces them; a tap's poke doesn't.
  // kNone for a newer reaction, as for playAnim.
  void endSay(uint32_t t, CutBy by);
  // How long a borrowed face in `mood` holds from t, for its `loops`: the
  // face's to say, the same on every screen.
  uint32_t holdMs(render::Mood mood, int loops, uint32_t t) const;
  // A `say` from `at`, which a reaction's animation can put after t.
  void startSay(const ReactionIn& in, uint32_t t, uint32_t at);
  // An invite's payoff says `take`, its bubble from `at`: no reaction's, so
  // it ends nothing but the `say` before it.
  void sayPayoff(int take, uint32_t at);
  // Every change goes through here: `f` changes the state at t, and if
  // what the face follows changed to another design, the eyes shut
  // briefly; a new look starts its design's clock. The backlight eases from
  // the level that was showing.
  template <class F>
  void change(uint32_t t, F f) {
    uint8_t lit = backlight(t);
    bool overridden = blOverride_;
    f();
    followInvite(t);
    face_->sync(sourceAt(t), contextAt(t), t);
    followLane(t);
    uint8_t level = blTarget(t);
    if (!blOverride_ && (level != blLevel_ || overridden)) blFade_ = true, blFrom_ = lit, blAt_ = t;
    blLevel_ = level;
    modelT_ = t;
    sweep(t);
  }
  // The reaction that last played: it starts, a part of it is cut short while
  // it plays, and it's played out once no part of it plays at t.
  void cut(uint32_t key, CutBy by);
  void sweep(uint32_t t);
  bool holds(uint32_t key, uint32_t t) const;
  void resync(uint32_t t);
  bool reactionOn(uint32_t t) const;
  // The finished turn named, as its reaction plays or lingers after (the
  // strip shows it); null for none, or one taken down early.
  const Done* finishOn(uint32_t t) const;
  // Something else takes the finished turn's place: it leaves.
  void takeDown(uint32_t t);
  bool listening(uint32_t t) const;    // `listening` is playing
  uint8_t blTarget(uint32_t t) const;  // the level the state asks for at t
  bool sayOn(uint32_t t) const;        // the `say` plays, or its bubble shows
  bool sayDue(uint32_t t) const;       // the `say` plays, or waits to
  bool exprOn(uint32_t t) const;
  bool signOn(uint32_t t) const;
  bool goldOn(uint32_t t) const;
  bool signDue(uint32_t t) const;  // the sign shows, or waits to
  Source sourceAt(uint32_t t) const;
  // What the strip shows: what the Mac last said, with no app or not, and
  // the finished turn named (null for none), whole.
  static render::Strip stripOf(const Model& m, bool noApp, const Done* finish);
  bool sleptThrough() const;  // meaningful with no app
  struct Parts {
    bool anim = false, say = false, face = false, sign = false, invite = false;
    bool any() const { return anim || say || face || sign || invite; }
  };
  Parts partsOf(const ReactionIn& in, uint32_t t) const;
  // The work stream as the Mac last said it, but held back while a greeting
  // plays or something else holds the screen.
  void followStream(uint32_t t);
  void touchAlone(uint32_t t);  // a touch wakes it, and starts kAloneSleepMs over
  void liftFinishSign(uint32_t t);
  const Done* stripFinish(uint32_t t) const;  // the finish the strip names
  render::Strip stripAt(uint32_t t) const {
    return sleepsOn(t) ? render::Strip{} : stripOf(model_, noApp(t), stripFinish(t));
  }
  // At every change: the strip kept while it shows, and its fade turned
  // when it comes or goes.
  void followLane(uint32_t t);
  // What the Mac last said, as the face may use it (render::FaceContext).
  render::FaceContext contextAt(uint32_t t) const;
  std::unique_ptr<render::Face> face_;

  Model model_;
  uint32_t lastState_ = 0;
  bool faceDown_ = false;
  bool bare_ = false;  // Device::bare
  // When the look (or needs you) last changed: the face's variations may
  // wait for it to have shown a while (`after`).
  uint32_t lookAt_ = 0;
  // Latched once the Mac has been silent kNoAppMs, so "no app" holds
  // however long the silence (the clock's differences wrap after 24 days).
  bool stale_ = false;
  // Touched with the Mac gone, until its next state (sleepsOn).
  bool touchedAlone_ = false;
  // Alone: when the Mac went quiet or the last touch came, and latched like
  // stale_ once kAloneSleepMs has passed since.
  uint32_t aloneFrom_ = 0;
  bool aloneAsleep_ = false;
  bool heard_ = false;       // a state has come, so a later one is the Mac's return
  bool blOverride_ = false;  // dbg.light, until the next state
  uint8_t blSet_ = 255;
  // The level the state asked for at the last change, like src_ for the
  // face, easing from blFrom_ since blAt_, over kBacklightEaseMs.
  uint8_t blLevel_ = 255;
  bool blFade_ = false;
  uint8_t blFrom_ = 255;
  uint32_t blAt_ = 0;
  Reaction reaction_;
  Done done_;
  Say say_;
  Sign sign_;
  // The gold low sign (ReactionIn::gold), from the reaction's start.
  Sign gold_;
  // The greeting playing, by its key; 0 for none.
  uint32_t greetKey_ = 0;
  // When the card last came or changed.
  uint32_t cardAt_ = 0;
  // Today's ring's bar.
  // Whether the screen is another's, or Boop's not looking: no bar then.
  // The reaction's reason (caption()), timed as its sign would be.
  Sign reason_;
  // The board's own last reason (touchCaption), and when.
  char ownReason_[kSignBytes] = "";
  uint32_t ownReasonAt_ = 0;
  void showOwn(const char* text, uint32_t t);
  // The reason shown from now, for a sign's shortest time.
  void setReason(const char* text, uint32_t t);
  const char* buddyName() const;
  // The invite: what it asks, its reaction's key (0 once that's played
  // out: the window after a miss, a late payoff), when its pose began and
  // when its stage did.
  struct Invite {
    enum Stage : uint8_t { kOff, kAhead, kPose, kPayoff, kShrug, kHeld, kLate };
    Stage stage = kOff;
    InviteIn in;
    uint8_t left = 1;  // the touches it still takes before it pays off
    uint32_t key = 0, poseAt = 0, at = 0;
    bool told = false;  // its end already went: no other goes (dropInvite)
  };
  Invite invite_;
  // Whether the reaction that played last was a finish, and a turn has
  // started since (the base back to working): the invite behind it is stale.
  bool lastWasFinish_ = false, turnSinceFinish_ = false;
  // The check that failed and hasn't passed since (kNone for none).
  render::ActKind failing_ = render::ActKind::kNone;
  // Its ends not yet taken: a miss may be followed by a late at once.
  InviteEnd inviteEnds_[2];
  int inviteEndCount_ = 0;
  void endInvite(const char* did, uint32_t at, bool injected = false);
  // Its stages that have run out by t, each at its own instant.
  void followInvite(uint32_t t);
  // When its stage next runs out; false for never.
  bool inviteDue(uint32_t& at) const;
  // It ends early, by `by` (kNone for a newer reaction's, which the kit has
  // ended): cut before its answer, a payoff stopped, a shrug ended into the
  // window after it.
  void cutInvite(CutBy by, uint32_t t);
  // Whether a part of `key` other than its invite plays at t.
  bool partsHold(uint32_t key, uint32_t t) const;
  bool inviteHolds(uint32_t key) const;
  // The sign that went last, fading out from goneAt_ (sign()).
  Sign gone_;
  uint32_t goneAt_ = 0;
  // The sign goes, at `at`: it fades out from then.
  void signGoes(uint32_t at);
  render::Stream stream_;
  // The reaction's expression: its mood from exprAt_ for exprMs_: as long
  // as the animation with it plays, or its loops; and at least as long as
  // the `say` with it.
  bool expr_ = false;
  render::Mood exprMood_ = render::kStartupMood;
  uint32_t exprAt_ = 0, exprMs_ = 0;
  // And its reply, "" for none: the face's while the expression shows.
  char exprReply_[kReplyBytes] = "";
  uint32_t exprKey_ = 0;
  // The reaction that last played while a part of it plays, with what
  // first cut its animation or its `say` short; then, once it's played out,
  // its end until Device takes it. Key 0 for none.
  PlayedOut playing_, playedOut_;
  // The taps in the run, the last at lastTap_; 0 before the first.
  int taps_ = 0;
  uint32_t lastTap_ = 0;
  bool pressed_ = false;
  uint32_t pressAt_ = 0;
  bool alerted_ = false;
  uint32_t alertAt_ = 0, alerts_ = 0;
  uint32_t modelT_ = 0;
  uint32_t reactionSeq_ = 0;
  // The lane: its opacity's ramp, and what the strip showed from at the
  // last change while it showed, copied, which it shows as it fades out.
  render::rig::Ramp lane_;
  Model laneModel_;
  Done laneFinish_;
  bool laneNoApp_ = false, laneFinishes_ = false;
};

}  // namespace app
