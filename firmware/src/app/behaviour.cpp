#include "app/behaviour.h"

#include "app/touch_reason.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "render/font.h"
#include "render/maths.h"
#include "render/tags.h"
#include "voice/effects.h"
#include "voice/player.h"

namespace app {

using render::after;
using render::within;

const char* cutByName(CutBy c) {
  switch (c) {
    case CutBy::kTap: return "tap";
    case CutBy::kNeedsYou: return "needs_you";
    case CutBy::kMicOn: return "mic_on";
    case CutBy::kFaceDown: return "facedown";
    default: return nullptr;
  }
}

render::SceneState baseFromName(const char* name) {
  render::SceneState s = render::stateFromName(name);
  return s == render::SceneState::kWorking || s == render::SceneState::kAsleep ? s : render::SceneState::kIdle;
}

// The Mac's four activities (`Act`); any other name, the four states no Mac
// sends any more (planning, searching, testing, delegating) among them, is
// plain working.
render::SceneState actFromName(const char* name) {
  using render::SceneState;
  SceneState s = render::stateFromName(name);
  switch (s) {
    case SceneState::kTerminal:
    case SceneState::kToolUse:
    case SceneState::kAnalyzing:
    case SceneState::kWaiting: return s;
    default: return SceneState::kWorking;
  }
}

// Forgets everything, what the Mac is owed included: the kit has already
// cut the reaction playing (dbg.reset resets its queue first).
void Behaviour::reset(uint32_t t, Rng& rng) {
  auto face = std::move(face_);
  *this = Behaviour(std::move(face));
  modelT_ = t;
  lastState_ = t;
  face_->reset(t, rng);
  change(t, [] {});
}

// ---- Time ------------------------------------------------------------------

bool Behaviour::noApp(uint32_t t) const { return stale_ || int32_t(t - lastState_) >= int32_t(kNoAppMs); }

// A Mac that goes to sleep is no news to a Boop already asleep: it sleeps on
// with no plug, until a touch shows why nothing answers. Its model is the
// last state, which nothing changes while the Mac is silent.
bool Behaviour::sleptThrough() const {
  return !touchedAlone_ && model_.base == render::SceneState::kAsleep && !model_.attn;
}

// Awake alone, Boop rests and the small plug says the Mac is gone. It falls
// asleep on the board's own clock, and that sleep has no plug either: a
// touch wakes it and shows it. So the plug is never on a sleeping Boop.
bool Behaviour::sleepsOn(uint32_t t) const { return noApp(t) && (aloneAsleep_ || sleptThrough()); }

bool Behaviour::reactionOn(uint32_t t) const {
  return reaction_.anim != render::SceneState::kNone && within(t, reaction_.at, reaction_.ms);
}

bool Behaviour::listening(uint32_t t) const {
  return reactionOn(t) && reaction_.anim == render::SceneState::kListening;
}

// What shows, first first: listening, needs you, then a tap's poke and the
// reactions, then the look. So while something needs you and while listening
// waits for the reply, a tap only dips the face. With no app a stale needs
// you holds nothing: a touch gets the board's own reaction.
bool Behaviour::held(uint32_t t) const { return (model_.attn && !noApp(t)) || listening(t); }

// Whether the face and sign of `in` are held at t: as held(t), but the
// reply to what you said shows over needs you, as listening does.
bool Behaviour::heldFrom(const ReactionIn& in, uint32_t t) const {
  const bool reply = in.expr && in.reply[0];
  return noApp(t) || (model_.attn && !reply) || listening(t);
}

bool Behaviour::sayOn(uint32_t t) const { return say_.take >= 0 && within(t, say_.at, say_.ms); }

bool Behaviour::sayDue(uint32_t t) const { return say_.take >= 0 && int32_t(t - say_.at) < int32_t(say_.ms); }

bool Behaviour::exprOn(uint32_t t) const { return expr_ && within(t, exprAt_, exprMs_); }

bool Behaviour::signOn(uint32_t t) const { return sign_.text[0] && within(t, sign_.at, sign_.ms); }
bool Behaviour::goldOn(uint32_t t) const { return gold_.text[0] && within(t, gold_.at, gold_.ms); }

bool Behaviour::signDue(uint32_t t) const { return sign_.text[0] && int32_t(t - sign_.at) < int32_t(sign_.ms); }

bool Behaviour::expression(uint32_t t, render::Mood& mood) const {
  if (!exprOn(t)) return false;
  mood = exprMood_;
  return true;
}

void Behaviour::advance(uint32_t t, Rng& rng) {
  // The stream's word forward finishes on its own; with no app, nothing works.
  if (noApp(t)) stream_.clear();
  stream_.prune(t);
  if (after(modelT_, t)) {  // the clock went back: no history to replay
    modelT_ = t;
    face_->rewind(t, rng);
    resync(t);
    return;
  }
  for (;;) {
    bool found = false;
    uint32_t next = t;
    auto consider = [&](uint32_t c) {
      if (after(c, modelT_) && !after(c, t) && (!found || after(next, c))) next = c, found = true;
    };
    if (reaction_.anim != render::SceneState::kNone) consider(reaction_.at + reaction_.ms);
    if (done_.agent[0] && done_.ending) consider(done_.endAt + done_.endMs);
    if (done_.agent[0] && !done_.signUp) consider(done_.at + kFinishSignByMs);
    if (say_.take >= 0) consider(say_.at + say_.ms);
    if (expr_) consider(exprAt_ + exprMs_);
    if (sign_.text[0]) consider(sign_.at + sign_.ms);
    if (reason_.text[0]) consider(reason_.at + reason_.ms);
    uint32_t inviteAt;
    if (inviteDue(inviteAt)) consider(inviteAt);
    consider(lastState_ + kNoAppMs);
    if (stale_ && !aloneAsleep_) consider(aloneFrom_ + kAloneSleepMs);
    uint32_t faceAt;
    if (face_->nextDue(modelT_, t, faceAt)) consider(faceAt);
    if (!found) break;
    // Everything due at `next`, in a fixed order.
    resync(next);
    face_->step(next, rng);
    change(next, [] {});
  }
  resync(t);
}

// Time-based changes at t: a reaction or its expression that has ended, the
// finished turn it named lingering, then gone, and the Mac's silence
// turning into "no app". First the timers that have run out are cleared,
// so none comes back when the clock's differences wrap after 2^31 ms
// (24.9 days); none of them is part of the source, so the face doesn't
// change.
void Behaviour::resync(uint32_t t) {
  if (say_.take >= 0 && !sayDue(t)) say_ = Say{};
  if (sign_.text[0] && !signDue(t)) signGoes(signEnd());
  if (gone_.text[0] && !within(t, goneAt_, render::rig::kFadeMs)) gone_ = Sign{};
  if (blFade_ && !within(t, blAt_, kBacklightEaseMs)) blFade_ = false;
  change(t, [&] {
    if (reaction_.anim != render::SceneState::kNone && !within(t, reaction_.at, reaction_.ms))
      reaction_.anim = render::SceneState::kNone;
    if (expr_ && !within(t, exprAt_, exprMs_)) expr_ = false;
    // The finished turn lingers from the instant no part of its reaction
    // plays, then goes; one whose own low sign said it just goes.
    if (done_.agent[0] && !done_.ending && !holds(done_.key, t))
      done_.ending = true, done_.endAt = t, done_.endMs = done_.ownSign ? kDoneLeaveMs : 0;
    liftFinishSign(t);
    if (done_.agent[0] && done_.ending && !done_.endMs) {
      const int32_t read = int32_t(done_.signAt + kLowSignMinMs - done_.endAt);
      done_.endMs = uint32_t(std::max(read, int32_t(kFinishLingerMs)));
    }
    if (done_.agent[0] && done_.ending && !within(t, done_.endAt, done_.endMs)) done_ = Done{};
    if (greetKey_ && !holds(greetKey_, t)) greetKey_ = 0, followStream(t);
    if (!stale_ && int32_t(t - lastState_) >= int32_t(kNoAppMs)) stale_ = true, aloneFrom_ = t, lookAt_ = t;
    if (stale_ && !aloneAsleep_ && !within(t, aloneFrom_, kAloneSleepMs)) aloneAsleep_ = true, lookAt_ = t;
  });
}

// ---- The reaction playing: how it ended (`ended`) -----------------------

// A reaction is played out when none of its parts plays: the animation,
// the `say` and its bubble, the expression, the sign. It was cut if its
// animation or its `say` was stopped early. Its expression holds on after
// its `say`, and ending that early doesn't cut it: the reaction was seen
// and heard. Only
// the reaction that last played is followed: it's the one the kit has
// playing, and the kit ended any before it when the queue started this one.
bool Behaviour::holds(uint32_t key, uint32_t t) const { return partsHold(key, t) || inviteHolds(key); }

bool Behaviour::partsHold(uint32_t key, uint32_t t) const {
  return (reactionOn(t) && reaction_.key == key) || (sayDue(t) && say_.key == key) || (exprOn(t) && exprKey_ == key) ||
         (signDue(t) && sign_.key == key);
}

// The first cut is the one reported.
void Behaviour::cut(uint32_t key, CutBy by) {
  if (playing_.key == key && playing_.by == CutBy::kNone) playing_.by = by;
}

// A greeting's sign is its point: one taken down before its time was cut, by
// this, whatever a touch reported before it, and the Mac tells it again.
void Behaviour::greetingSignCut(CutBy by, uint32_t t) {
  if (greetKey_ && signDue(t) && sign_.key == greetKey_ && playing_.key == greetKey_) playing_.by = by;
}

void Behaviour::sweep(uint32_t t) {
  if (playing_.key && !holds(playing_.key, t)) playedOut_ = playing_, playing_ = PlayedOut{};
}

bool Behaviour::takePlayedOut(PlayedOut& p) {
  if (!playedOut_.key) return false;
  p = playedOut_;
  playedOut_ = PlayedOut{};
  return true;
}

bool Behaviour::nextEnd(uint32_t from, uint32_t to, uint32_t& at) const {
  bool found = false;
  auto consider = [&](uint32_t c) {
    if (after(c, from) && !after(c, to) && (!found || after(at, c))) at = c, found = true;
  };
  if (reaction_.anim != render::SceneState::kNone) consider(reaction_.at + reaction_.ms);
  if (say_.take >= 0) consider(say_.at + say_.ms);
  if (expr_) consider(exprAt_ + exprMs_);
  if (sign_.text[0]) consider(sign_.at + sign_.ms);
  uint32_t inviteAt;
  if (inviteDue(inviteAt)) consider(inviteAt);
  return found;
}

// ---- Messages --------------------------------------------------------------

// The Mac picks the words and when to ring. Both belong to the
// request on screen and expire with it.
static bool canNudge(const Model& m, uint32_t id) {
  return m.attn && id && id == m.attnId && m.vol > 0 && !render::hasTag(m.when, "oncall") &&
         !render::hasTag(m.when, "speaking");
}

const char* Behaviour::nudgeBlock(uint32_t id, uint32_t t) const {
  if (faceDown_) return "facedown";
  if (noApp(t)) return "no_app";
  if (listening(t)) return "listening";
  if (!canNudge(model_, id)) return model_.attn ? "needs_you" : "nothing";
  return nullptr;
}

void Behaviour::onState(const Model& m, uint32_t t) {
  change(t, [&] {
    // Only an older Mac without a request number needs the agent and
    // project to identify a new request. Names can arrive after the ask.
    const bool had = model_.attn;
    const bool renamed = !m.attnId && (std::strcmp(model_.agent, m.agent) || std::strcmp(model_.project, m.project));
    const bool fresh = m.attn && (!had || m.attnId != model_.attnId || renamed);
    // Another visual starts the looks' rotation over: the face picks its
    // first variation itself, from those that fit now.
    const bool back = noApp(t);
    bool look = back || m.attn != model_.attn || m.look() != model_.look();
    // A call coming on, or Boop falling asleep, ends an invite: on a call it
    // keeps still, and asleep it asks for nothing. Its reaction plays out.
    // A new turn starting ends one still asking too, the last turn's high
    // five being no news of the new one's; an ask held at its side stays.
    const bool call = render::hasTag(m.when, "oncall") && !render::hasTag(model_.when, "oncall");
    const bool turned = m.base == render::SceneState::kWorking && model_.base != render::SceneState::kWorking;
    if (turned) turnSinceFinish_ = true;
    if (call || (m.base == render::SceneState::kAsleep && model_.base != render::SceneState::kAsleep)) {
      cutInvite(CutBy::kNone, t);
      if (invite_.stage == Invite::kHeld) invite_ = Invite{};
    } else if (turned) {
      cutInvite(CutBy::kNone, t);
    }
    // A card rises as it comes; a picture rises once, as it first shows or
    // changes kind, and updates in place after.
    // A sign that came as a check failed goes as that check passes, and
    // the face it holds with it: the top line says it passed now, and the
    // fix's own Moment, waiting behind it, plays at once.
    if (sign_.failed != render::ActKind::kNone && signDue(t) && m.workAct.kind == sign_.failed &&
        m.workAct.result == render::ActResult::kPass) {
      if (exprOn(t) && exprKey_ == sign_.key) exprMs_ = t - exprAt_;
      if (after(sign_.at, t))
        sign_ = Sign{};  // not up yet: it never shows
      else
        sign_.ms = t - sign_.at;
    }
    // The check failing until it passes: a sign that waited past the
    // failure's showing is still that failure's.
    if (m.workAct.result == render::ActResult::kFail) failing_ = m.workAct.kind;
    if (m.workAct.result == render::ActResult::kPass && m.workAct.kind == failing_) failing_ = render::ActKind::kNone;
    if (!m.card.same(model_.card) || m.pic.kind != model_.pic.kind || m.show.on != model_.show.on ||
        std::strcmp(m.show.headline, model_.show.headline))
      cardAt_ = t;
    model_ = m;
    if (look) lookAt_ = t, face_->newLook();
    lastState_ = t;
    stale_ = false;
    touchedAlone_ = aloneAsleep_ = false;
    blOverride_ = false;
    if (fresh) {  // a new needs-you: its performance plays from the start, and it wins
      alerted_ = true, alertAt_ = t, ++alerts_;
      face_->alert(t, had);
      // Listening is the one reaction that plays on, so
      // push-to-talk still works.
      if (reactionOn(t) && !listening(t))
        cut(reaction_.key, CutBy::kNeedsYou), reaction_.anim = render::SceneState::kNone;
      done_ = Done{};  // its own screen takes the face at once
      if (sayDue(t)) cut(say_.key, CutBy::kNeedsYou);
      greetingSignCut(CutBy::kNeedsYou, t);
      greetKey_ = 0;
      say_ = Say{};  // the new request takes the speaker
      cutInvite(CutBy::kNeedsYou, t);
      sign_ = gone_ = reason_ = gold_ = Sign{};
      expr_ = false;
    } else if (say_.attnId && !canNudge(m, say_.attnId)) {
      cut(say_.key, CutBy::kNeedsYou);
      say_ = Say{};
    }
    // Answered on the Mac (`attn` leaves), or back after no app: the face
    // shows what the state says. The Mac's return gets a small hello of the
    // board's own, unless Boop has something else to show or is asleep. A
    // first state after power-on isn't a return.
    if (back && heard_ && !m.attn && m.base != render::SceneState::kAsleep && !faceDown_ && !listening(t))
      playAnim(render::SceneState::kNotice, t, CutBy::kNone, 1, m.mood, 0);
    heard_ = true;
  });
  followStream(t);
}

void Behaviour::followStream(uint32_t t) {
  const Model& m = model_;
  const bool greeting = greetingOn(t);
  // A greeting clears the stream at once, and its lanes come back after
  // it, as after a needs-you.
  const bool held = m.attn || greeting;  // each holds the screen
  stream_.setLanes(m.lanes, greeting ? 0 : m.laneCount, m.base == render::SceneState::kWorking && !held, held, t);
  stream_.setAct(greeting ? render::Stream::ActIn{} : m.workAct, held || listening(t), t);
}

// A reaction with an animation replaces the one playing, and its `say` too;
// the animation plays its loops of its design. A `say` on its own plays
// over whatever face is showing, replacing any `say`. With
// an animation, the `say` starts at its design's voice window,
// and the animation holds on until the `say` and its bubble are over
// rather than the `say` being hurried. A reaction with an expression draws
// the design showing in its mood for as long as its animation plays, or
// with none for its loops of the design it's drawn in, and at least as long
// as its `say` and bubble; a face on its own (no animation, no `say`) plays
// just that, leaving any `say` playing. A reaction's sign is held up from
// its start for as long as any of its other parts plays, and at least
// kSignMinMs; a newer reaction's animation or `say` takes it down with the
// `say`, and a sign on its own plays too. What outranks the reactions:
// no app, and while something needs you no animation
// takes the face over and only its own nudge can speak. A reaction
// that would play nothing isn't admitted: the kit skips it, with why.
//
// Listening plays even while something needs you, and holds
// until the reply: a reaction with a `say` is the reply, and ends it before
// playing as it would have; so does stop_listening, which does nothing
// else. Nothing else ends it or plays while it waits: not a rule's
// reaction, a finish or a face without a `say`. A listening reaction while listening carries on with the same
// design, its time starting over.
// The reply to what you said (`reply`, with a face) shows over needs you
// too, as listening did: its face, its clip and its sign, but no `say`;
// then the needs-you screen is back.
// Which parts of `in` play at t. With no app no reaction from the Mac does.
Behaviour::Parts Behaviour::partsOf(const ReactionIn& in, uint32_t t) const {
  Parts p;
  if (in.attnId) {
    p.say = in.take >= 0 && !nudgeBlock(in.attnId, t);
    return p;
  }
  const bool listen = in.anim == render::SceneState::kListening;
  p.anim = in.anim != render::SceneState::kNone && (listen || !(noApp(t) || held(t)));
  p.say = in.take >= 0 && !model_.attn && !noApp(t);
  p.face = in.expr && !heldFrom(in, t);  // listening, if it's still on, holds the face
  p.sign = (in.sign[0] || in.gold[0]) && !heldFrom(in, t);
  p.invite = in.invite.pose != render::InvitePose::kNone && face_->drawsInvites() && !listen && !noApp(t) && !held(t);
  return p;
}

const char* Behaviour::admit(const ReactionIn& in, uint32_t t) {
  const bool listen = in.anim == render::SceneState::kListening;
  const bool wasListening = listening(t);
  if (wasListening && !listen && !in.attnId && (in.said || in.empty))
    change(t, [&] { reaction_.anim = render::SceneState::kNone; });
  if (in.empty) return wasListening ? nullptr : "not_listening";
  if (faceDown_ && !listen) return "facedown";  // do not disturb
  // The invite behind a finish, once a new turn has started: old news. A
  // finish that invites itself is the new turn's own.
  const bool finishes = in.anim == render::SceneState::kTaskComplete || in.anim == render::SceneState::kReplyReady;
  if (in.invite.pose != render::InvitePose::kNone && !finishes && lastWasFinish_ && turnSinceFinish_) return "stale";
  if (partsOf(in, t).any()) return nullptr;
  if (noApp(t)) return "no_app";
  if (noteOnly(in)) return listening(t) ? "listening" : model_.attn ? "needs_you" : nullptr;
  if (listening(t)) return "listening";
  if (model_.attn) return "needs_you";
  return "nothing";
}

bool Behaviour::play(const ReactionIn& in, uint32_t t) {
  const bool listen = in.anim == render::SceneState::kListening;
  const Parts parts = partsOf(in, t);
  const bool anim = parts.anim, say = parts.say, face = parts.face, sign = parts.sign;
  if (!parts.any()) return false;  // stop_listening: admit did it all
  // The Mac's words for the touch the board already said why of.
  const bool own =
      in.reason[0] && ownReason_[0] && within(t, ownReasonAt_, kOwnReasonMs) && !std::strcmp(in.reason, ownReason_);
  const Sign ownUp = own && within(t, reason_.at, reason_.ms) ? reason_ : Sign{};
  change(t, [&] {
    // A newer reaction takes the face from another's invite and from a
    // late payoff. A line goes over them.
    const bool finish = in.anim == render::SceneState::kTaskComplete || in.anim == render::SceneState::kReplyReady;
    lastWasFinish_ = anim && finish;
    if (lastWasFinish_) turnSinceFinish_ = false;
    if (invite_.stage != Invite::kHeld && invite_.key != in.key && !isLine(in)) cutInvite(CutBy::kNone, t);
    // An ask held is taken back by the next finished turn: the news is that
    // turn's now.
    if (invite_.stage == Invite::kHeld && anim && finish) invite_ = Invite{};
    // Its own waits for the rest of it to play (followInvite). A new one
    // takes the place of one held after the last one's miss.
    if (parts.invite) {
      invite_ = Invite{};
      invite_.stage = Invite::kAhead, invite_.in = in.invite, invite_.key = in.key, invite_.at = t;
      invite_.left = in.invite.times;
    }
    // A reaction from the Mac takes the finished turn named down, unless
    // it names one itself: its animation a finish, or none.
    const bool names = in.whoAgent && in.whoAgent[0] && (anim ? finish : in.anim == render::SceneState::kNone);
    if (!names) takeDown(t);
    const render::Mood mood = in.expr ? in.mood : model_.mood;  // the mood it's drawn in
    uint32_t voice = 0;                                         // when its `say` starts, from t
    if (anim && listen && listening(t)) {
      reaction_.ms = (t - reaction_.at) + kListenMs + kReplyWaitMs;
      reaction_.key = in.key;
      reaction_.id = in.id;
    } else if (anim) {
      endSay(t, CutBy::kNone);
      playAnim(in.anim, t, CutBy::kNone, in.loops, mood, in.variant, in.outcome);
      reaction_.key = in.key;
      reaction_.id = in.id;
      if (!listen) voice = face_->voiceMs(mood, in.anim, in.variant);
    }
    if (say) {
      startSay(in, t, t + voice);
      say_.key = in.key;
      if (anim && !listen && voice + say_.ms > reaction_.ms) reaction_.ms = voice + say_.ms;
    }
    if (in.expr) {
      expr_ = true;
      exprMood_ = in.mood;
      exprAt_ = t;
      copyStr(exprReply_, sizeof(exprReply_), in.reply[0] ? in.reply : in.clip);
      exprMs_ = anim ? reaction_.ms : holdMs(in.mood, in.loops, t);
      if (say && voice + say_.ms > exprMs_) exprMs_ = voice + say_.ms;
      exprKey_ = in.key;
    }
    // A newer reaction takes the gold down, as it takes the reason.
    gold_ = Sign{};
    if (sign && in.gold[0]) {  // as a low sign's, and as long as the rest of it plays
      copyStr(gold_.text, sizeof(gold_.text), in.gold);
      gold_.mark = in.goldMark;
      gold_.at = t;
      gold_.ms = kLowSignMinMs;
      if (anim && !listen) gold_.ms = std::max(gold_.ms, reaction_.ms);
      if (in.expr) gold_.ms = std::max(gold_.ms, exprMs_);
      gold_.key = in.key;
    }
    // A remark, or the agent's line, goes under the turn's name on its card.
    const bool under = names && in.low && in.after;
    if (sign && in.sign[0] && !under) {  // as long as the rest of it plays, from now, and long enough to read
      copyStr(sign_.text, sizeof(sign_.text), in.sign);
      sign_.reply = in.expr && in.reply[0];
      sign_.low = in.low;
      sign_.xp = in.low ? in.xp : 0;
      const render::Stream::ActIn& act = model_.workAct;
      sign_.failed = act.result == render::ActResult::kFail ? act.kind : failing_;
      sign_.at = t;
      sign_.ms = in.low ? kLowSignMinMs : kSignMinMs;
      if (anim && !listen) sign_.ms = std::max(sign_.ms, reaction_.ms);
      if (say) sign_.ms = std::max(sign_.ms, voice + say_.ms);
      if (in.expr) sign_.ms = std::max(sign_.ms, exprMs_);
      sign_.key = in.key;
      // It waits until the words end, which have the same place on the
      // screen, and the face it came with holds while it's read. A line's
      // own sign is what is read, from the start (`words`).
      if (say && !isLine(in)) {
        sign_.at = say_.at + say_.ms;
        sign_.ms = in.low ? kLowSignMinMs : kSignMinMs;
        if (in.expr) exprMs_ = std::max(exprMs_, sign_.at + sign_.ms - exprAt_);
      }
    }
    // Why it plays, in the lane, as long as its sign would show; a newer
    // reaction with none takes the old one down.
    reason_ = Sign{};
    if (in.reason[0] && (anim || face || say || sign)) {
      copyStr(reason_.text, sizeof(reason_.text), in.reason);
      reason_.reply = in.expr && in.reply[0];
      reason_.at = t;
      reason_.ms = kSignMinMs;
      if (anim && !listen) reason_.ms = std::max(reason_.ms, reaction_.ms);
      // A face that has one row for both shows the bubble first: the reason
      // stays to be read after the words.
      if (say) reason_.ms = std::max(reason_.ms, voice + say_.ms + kSignMinMs);
      if (in.expr) reason_.ms = std::max(reason_.ms, exprMs_);
      reason_.key = in.key;
      if (own) {
        // One caption, on through this too; with it gone, not again.
        const uint32_t ms = reason_.ms;
        reason_ = ownUp;
        if (reason_.text[0]) reason_.ms = std::max(reason_.ms, (t - reason_.at) + ms);
      }
    }
    if (names) {
      done_ = Done{};
      render::foldName(in.whoAgent, int(sizeof(done_.agent)) - 1, done_.agent, sizeof(done_.agent));
      render::foldName(in.whoThread, int(sizeof(done_.thread)) - 1, done_.thread, sizeof(done_.thread));
      // A face for a finished turn (another agent's, small) may say how it ended.
      done_.outcome = anim ? reaction_.outcome : in.outcome;
      done_.xp = in.xp;
      done_.whole = anim;
      done_.id = in.id, done_.key = in.key, done_.at = t;
      done_.ownSign = sign && in.low && in.sign[0] && !under;
      if (under) copyStr(done_.note, sizeof(done_.note), in.sign);
      done_.inRow = in.inRow;
      liftFinishSign(t);
      // The finish says how the turn ended: its falling word goes.
      if (anim && finish) stream_.endTurnWord();
    }
    if (in.key) playing_ = PlayedOut{in.key, CutBy::kNone};
    greetKey_ = in.greeting ? in.key : 0;
    followStream(t);
  });
  return say;
}

uint8_t Behaviour::pick(render::SceneState a, render::Mood mood, int wanted, render::Outcome o, Rng& rng,
                        int loops) const {
  return face_->pick(a, mood, wanted, o, rng, loops);
}

// The animation playing is cut short, by `by`; the `say` and the
// expression play on (endSay ends them).
void Behaviour::playAnim(render::SceneState a, uint32_t t, CutBy by, int loops, render::Mood mood, uint8_t variant,
                         render::Outcome outcome) {
  if (by != CutBy::kNone && reactionOn(t)) cut(reaction_.key, by);
  reaction_ = Reaction{};
  takeDown(t);  // the face is taken
  reaction_.anim = a;
  reaction_.variant = variant;
  reaction_.loops = loops;
  reaction_.at = t;
  reaction_.requestedOutcome = outcome;
  if (a == render::SceneState::kListening) {
    reaction_.ms = kListenMs + kReplyWaitMs;
    reaction_.playMs = UINT32_MAX;  // its design loops on until the reply
  } else {
    reaction_.ms = reaction_.playMs = uint32_t(loops) * face_->loopMs(mood, a, variant);
  }
  reaction_.outcome = face_->outcome(mood, a, variant, outcome);
  face_->started(a, mood, variant, outcome);
}

// A new reaction replaces the `say` playing, cut short by `by`, and its
// expression and sign.
void Behaviour::endSay(uint32_t t, CutBy by) {
  if (by != CutBy::kNone && sayDue(t)) cut(say_.key, by);
  say_ = Say{};
  expr_ = false;
  if (signOn(t)) signGoes(t);
  sign_ = reason_ = gold_ = Sign{};
  ++reactionSeq_;
}

// Over an animation still playing, it holds at least until that is over. A
// later change of look or animation doesn't move the end.
uint32_t Behaviour::holdMs(render::Mood mood, int loops, uint32_t t) const {
  const uint32_t ms = face_->holdMs(mood, loops, t);
  return reactionOn(t) ? std::max(ms, reaction_.at + reaction_.ms - t) : ms;
}

void Behaviour::startSay(const ReactionIn& in, uint32_t t, uint32_t at) {
  endSay(t, CutBy::kNone);  // a new `say` ends the last one and the last reaction's expression
  Say& s = say_;
  s.attnId = in.attnId;
  s.take = in.take;
  s.then = voice::takeText(in.then) ? in.then : -1;
  std::snprintf(s.text, sizeof(s.text), s.then >= 0 ? "%s %s" : "%s", voice::takeText(in.take),
                voice::takeText(s.then));
  s.speakMs = voice::sayMs(s.take, s.then);
  s.at = at;
  s.ms = s.speakMs + kBubbleReadMs;
}

void Behaviour::sayPayoff(int take, uint32_t at) {
  if (!voice::takeText(take)) return;
  Say& s = say_;
  s = Say{};
  s.take = take;
  std::snprintf(s.text, sizeof(s.text), "%s", voice::takeText(take));
  s.speakMs = voice::sayMs(take, -1);
  s.at = at;
  s.ms = s.speakMs + kBubbleReadMs;
  ++reactionSeq_;
}

// ---- Inputs ----------------------------------------------------------------

void Behaviour::pressDown(uint32_t t) {
  pressed_ = true;
  pressAt_ = t;
  touchAlone(t);
}

void Behaviour::touchAlone(uint32_t t) {
  if (noApp(t)) change(t, [&] { touchedAlone_ = true, aloneAsleep_ = false, aloneFrom_ = t; });
}

void Behaviour::pressUp() { pressed_ = false; }

// Every tap counts in the run, those that only dip the face too, as the
// Mac counts pokes; while the face is held, or while the brain's finish
// names whose turn it was (the Mac opens that thread), a tap shows the
// press dip only. Otherwise it plays poked in Boop's mood, or tap_spam from the run's
// third tap on, cutting the animation playing. A brain reaction's `say` and
// expression play on over it, so a barrage doesn't cut short the one
// answer it gets.
const char* Behaviour::tap(uint32_t t, Rng& rng) {
  touchAlone(t);
  bool inRun = taps_ > 0 && int32_t(t - lastTap_) < int32_t(kTapRunMs);
  taps_ = inRun ? std::min(taps_ + 1, 1000) : 1;
  lastTap_ = t;
  if (held(t) || finishShown(t)) return "dip";
  const render::SceneState a = taps_ >= kTapSpamFrom ? render::SceneState::kTapSpam : render::SceneState::kPoked;
  const uint8_t v = pick(a, model_.mood, 0, render::Outcome::kNone, rng);
  change(t, [&] { playAnim(a, t, CutBy::kTap, 1, model_.mood, v); });
  if (face_->captionsTouches()) {
    char text[kSignBytes];
    pokeReason(taps_, model_.base == render::SceneState::kAsleep, buddyName(), kSignGlyphs, text, sizeof(text));
    showOwn(text, t);
  }
  return render::stateName(a);
}

const char* Behaviour::press(uint32_t t, Rng& rng) {
  if (noApp(t) || !(model_.attn || model_.idle > 0)) return tap(t, rng);
  taps_ = 0;
  // While something needs you its screen stays up: the Mac opens it.
  gesture(render::Gesture::kHandoff, t);
  return "handoff";
}

void Behaviour::gesture(render::Gesture g, uint32_t t) {
  touchAlone(t);
  if (held(t) || (g != render::Gesture::kHandoff && finishShown(t))) return;
  const int n = face_->variants(model_.mood, render::SceneState::kGesture);
  const uint8_t v = uint8_t(int(g) < n ? int(g) : 0);
  change(t, [&] { playAnim(render::SceneState::kGesture, t, CutBy::kTap, 1, model_.mood, v); });
  touchCaption(render::gestureName(g), t);
}

const char* Behaviour::buddyName() const { return model_.buddy[0] ? model_.buddy : render::kBuddyName; }

void Behaviour::touchCaption(const char* gesture, uint32_t t) {
  char text[kSignBytes];
  if (face_->captionsTouches() && touchReason(gesture, buddyName(), kSignGlyphs, text, sizeof(text))) showOwn(text, t);
}

// Long enough to read, and no more, since it has the strip's place in the lane;
// a say's bubble goes on above it.
void Behaviour::showOwn(const char* text, uint32_t t) {
  change(t, [&] {
    copyStr(ownReason_, sizeof(ownReason_), text);
    ownReasonAt_ = t;
    setReason(text, t);
  });
}

void Behaviour::setReason(const char* text, uint32_t t) {
  reason_ = Sign{};
  copyStr(reason_.text, sizeof(reason_.text), text);
  reason_.at = t;
  reason_.ms = kSignMinMs;
}

bool Behaviour::noteOnly(const ReactionIn& in) {
  return in.reason[0] && in.anim == render::SceneState::kNone && !in.expr && !in.said && !in.empty && !in.sign[0] &&
         in.invite.pose == render::InvitePose::kNone;
}

bool Behaviour::isLine(const ReactionIn& in) {
  return in.anim == render::SceneState::kNone && in.low && in.sign[0] && !in.whoAgent &&
         in.invite.pose == render::InvitePose::kNone;
}

void Behaviour::note(const char* text, uint32_t t) {
  change(t, [&] {
    if (!(reason_.text[0] && within(t, reason_.at, reason_.ms))) setReason(text, t);
  });
}

// BOOT held: listening at once, even while something needs you, cutting
// whatever else plays as a tap would. Already listening (the Mac's own
// mic), it carries on with the same design.
void Behaviour::talkOn(uint32_t t, Rng& rng) {
  if (noApp(t)) return;  // nobody to hear it
  change(t, [&] {
    if (listening(t)) {
      reaction_.ms = (t - reaction_.at) + kListenMs + kReplyWaitMs;
    } else {
      uint8_t v = pick(render::SceneState::kListening, model_.mood, 0, render::Outcome::kNone, rng);
      cutInvite(CutBy::kMicOn, t);
      greetingSignCut(CutBy::kMicOn, t);
      endSay(t, CutBy::kTap);
      playAnim(render::SceneState::kListening, t, CutBy::kTap, 1, model_.mood, v);
    }
  });
}

// Let go, or capped: listening carries on, with no new blend, and waits
// at most kReplyWaitMs for the reply. If it isn't playing any more (the
// Mac ended it), there's nothing to wait on.
void Behaviour::talkOff(uint32_t t) {
  change(t, [&] {
    if (listening(t) && reaction_.ms > (t - reaction_.at) + kReplyWaitMs)
      reaction_.ms = (t - reaction_.at) + kReplyWaitMs;
  });
}

// ---- What shows ------------------------------------------------------------

render::SceneState Behaviour::look(uint32_t t) const {
  if (noApp(t)) return sleepsOn(t) ? render::SceneState::kAsleep : render::SceneState::kIdle;
  return model_.attn ? render::SceneState::kNeedsYou : model_.look();
}

// An animation (listening only, while something needs you) over the look:
// needs you's, or what the agents are doing, idle, working or asleep. With
// no app, the board's own touches over resting or asleep, in the last mood:
// what the Mac asked for is over.
Behaviour::Source Behaviour::sourceAt(uint32_t t) const {
  Source s;
  const bool alone = noApp(t);
  s.mood = !alone && exprOn(t) ? exprMood_ : model_.mood;  // the reaction's expression, or the mood
  s.look = look(t);
  s.lookVariant = alone ? 0 : face_->lookVariant();  // no Mac to pick a variation: the first
  const bool own = reaction_.anim == render::SceneState::kPoked || reaction_.anim == render::SceneState::kTapSpam ||
                   reaction_.anim == render::SceneState::kGesture;
  if (reactionOn(t) && (!alone || own)) {
    s.anim = reaction_.anim;
    s.at = reaction_.at;
    s.animVariant = reaction_.variant;
    s.loops = reaction_.loops;
    s.id = reaction_.id;
    s.outcome = reaction_.requestedOutcome;
    s.playMs = reaction_.playMs;
  }
  return s;
}

render::FaceContext Behaviour::contextAt(uint32_t t) const {
  render::FaceContext c;
  c.mood = model_.mood;
  c.look = model_.look();
  c.working = model_.base == render::SceneState::kWorking;
  c.mayVary = !held(t) && !reactionOn(t) && !exprOn(t) && invite_.stage == Invite::kOff;
  c.base = model_.base;
  c.act = model_.act;
  c.chat = model_.chat;
  c.attention = model_.attn;
  c.borrowed = exprOn(t);
  const bool alone = noApp(t);
  c.alone = alone;
  if (alone) {
    c.look = c.base = look(t);
    c.working = c.mayVary = c.attention = c.borrowed = false;
    c.act = render::FaceContext{}.act;
    c.chat = render::Chat::kNone;
  }
  if (c.borrowed) c.reply = exprReply_, c.replyAt = exprAt_;
  c.invite = inviteShow(t);
  c.attentionId = model_.attnId;
  c.attentionKind = model_.attnKind;
  c.agent = model_.agent;
  c.project = model_.project;
  c.thread = model_.name;
  c.more = model_.more;
  // With no app the Mac's tags are stale: a night's or a holiday's would
  // stay up all the next day.
  c.when = alone && !sleptThrough() ? 0 : model_.when;
  if (!alone && model_.pointer.on)
    c.pointer = true, c.pointerNear = model_.pointer.near, c.pointerX = model_.pointer.x, c.pointerY = model_.pointer.y;
  c.lookMs = t - lookAt_;
  c.pace = c.working && look(t) != render::SceneState::kNeedsYou ? render::workPace(model_.busy) : 100;
  // Energy: on the lids, and the idle look's tempo while nothing plays
  // over it, so a reaction to you is never slowed.
  c.energy = alone ? render::Energy::kNormal : model_.energy;
  if (c.look == render::SceneState::kIdle && !reactionOn(t) && !exprOn(t))
    c.pace = c.energy == render::Energy::kTired    ? render::kTiredPace
             : c.energy == render::Energy::kBright ? render::kBrightPace
                                                   : c.pace;
  return c;
}

// The design and its clock: an animation's from when it began, starting
// over each loop and resting on its last frame once its loops are over, a
// look's from when the look began. On top: a blink, or the blink that hides
// a change of design; the mouth an "o" while the take, or the Mac's
// speech as it comes, is loud;
// and the press's dip.
render::SceneShow Behaviour::show(uint32_t t) const {
  bool mouth = streamMouth_;
  if (sayOn(t)) {
    uint32_t lt = t - say_.at;
    mouth = lt < say_.speakMs && voice::sayMouthOpen(say_.take, say_.then, lt);
  }
  return face_->show(t, mouth, pressed_ ? kPressPx : 0);
}

bool Behaviour::pressEasing(uint32_t t) const { return pressed_ && within(t, pressAt_, kPressEaseMs); }

// Dims with the asleep look, eased over kBacklightEaseMs.
uint8_t Behaviour::backlight(uint32_t t) const {
  if (blOverride_) return blSet_;
  int target = blLevel_;
  if (!blFade_ || !within(t, blAt_, kBacklightEaseMs)) return uint8_t(target);
  return uint8_t(blFrom_ + (target - blFrom_) * render::ease(int(t - blAt_), int(kBacklightEaseMs)) / 1024);
}

void Behaviour::setFaceDown(bool down, uint32_t t) {
  change(t, [&] {
    faceDown_ = down;
    if (down) greetingSignCut(CutBy::kFaceDown, t);
    if (down) cutInvite(CutBy::kFaceDown, t);
    if (down && say_.take >= 0) endSay(t, CutBy::kNone);
    if (down && signOn(t)) signGoes(t);
    if (down) sign_ = reason_ = gold_ = Sign{};
  });
}

uint8_t Behaviour::blTarget(uint32_t t) const {
  if (noApp(t)) return faceDown_ ? 20 : sleepsOn(t) ? 60 : 255;  // dimmed as with the Mac
  if (model_.attn) return 255;                                   // dimming never hides "needs you"
  if (faceDown_) return 20;                                      // face down: do not disturb
  if (model_.base == render::SceneState::kAsleep) return 60;
  return 255;
}

const Behaviour::Done* Behaviour::finishOn(uint32_t t) const {
  if (!done_.agent[0] || !done_.named) return nullptr;
  return !done_.ending || within(t, done_.endAt, done_.endMs) ? &done_ : nullptr;
}

void Behaviour::takeDown(uint32_t t) {
  if (!done_.agent[0] || !done_.named) return;
  // One already lingering may go sooner than it would leave.
  const bool sooner = done_.ending && !after(done_.endAt + done_.endMs, t + kDoneLeaveMs);
  done_.named = false;
  if (!sooner) done_.ending = true, done_.endAt = t, done_.endMs = kDoneLeaveMs;
}

// As its reaction's words end, at once with none, or kFinishSignByMs in.
void Behaviour::liftFinishSign(uint32_t t) {
  if (!done_.agent[0] || done_.signUp) return;
  // Its words, then a sign it holds up.
  const bool talking = (sayDue(t) && say_.key == done_.key) || (signDue(t) && !sign_.low && sign_.key == done_.key);
  if (!talking || int32_t(t - done_.at) >= int32_t(kFinishSignByMs)) done_.signUp = true, done_.signAt = t;
}

const Behaviour::Done* Behaviour::stripFinish(uint32_t t) const {
  const Done* f = finishOn(t);
  return f && f->signUp && face_->holdsUpFinish() ? nullptr : f;
}

uint32_t Behaviour::finishShown(uint32_t t) const {
  const Done* f = finishOn(t);
  return f ? f->id : 0;
}

render::DoneShow Behaviour::done(uint32_t t) const {
  render::DoneShow d;
  if (!done_.agent[0] || noApp(t) || model_.attn) return d;
  if (done_.ending && !within(t, done_.endAt, done_.endMs)) return d;
  d.agent = done_.agent, d.thread = done_.thread, d.outcome = done_.outcome, d.xp = done_.xp;
  d.whole = done_.whole, d.note = done_.note, d.inRow = done_.inRow;
  d.ms = t - done_.at;
  d.leftMs = done_.ending ? int32_t(done_.endAt + done_.endMs - t) : -1;
  if (done_.signUp && !done_.ownSign && within(t, done_.signAt, kFinishCardMs)) {
    d.signMs = int32_t(t - done_.signAt);
    d.signLeftMs = int32_t(done_.signAt + kFinishCardMs - t);
    if (d.leftMs >= 0) d.signLeftMs = std::min(d.signLeftMs, d.leftMs);
  }
  return d;
}

// With no app the Mac's counts are stale, so only the unplugged
// icon shows. While the brain's reaction to a finished turn plays, and as
// it lingers, whose turn it was.
render::Strip Behaviour::stripOf(const Model& m, bool noApp, const Done* finish) {
  render::Strip s;
  s.noApp = noApp;
  if (s.noApp) return s;
  s.busy = m.busy;
  s.idle = m.idle;
  s.helpers = m.helpers;
  // The Mac sends a to-do list only while an agent works and nothing
  // needs you.
  s.todoDone = m.todoDone;
  s.todoTotal = m.todoTotal;
  if (m.attn) {
    s.agent = m.agent, s.project = m.project, s.name = m.name, s.more = m.more;
    s.attnKind = render::pipAskOf(m.attnKind);
  }
  // The agents, from one, whatever else shows: the front one's name heads
  // the screen, and the row has the others, one that needs you among them.
  s.pipCount = m.pipCount;
  for (int i = 0; i < m.pipCount; ++i) {
    s.pipKind[i] = m.pipKind[i], s.pipSlot[i] = m.pipSlot[i];
    s.pipName[i] = m.pipName[i], s.pipId[i] = m.pipId[i];
  }
  s.total = m.total, s.watch = m.watch, s.who = m.who;
  s.todayTurns = m.todayTurns, s.todayXp = m.todayXp;
  if (finish) s.doneAgent = finish->agent, s.doneThread = finish->thread, s.doneOutcome = finish->outcome;
  return s;
}

// Every change goes through change(), so the strip comes and goes only at
// one, at the exact millisecond it did: a message's, or a time-based
// change's that advance stops at (no app, a finish's linger ending).
void Behaviour::followLane(uint32_t t) {
  const bool shows = stripAt(t).shows();
  const Done* finish = stripFinish(t);
  if (shows) laneModel_ = model_, laneNoApp_ = plugShows(t), laneFinishes_ = finish != nullptr;
  if (shows && finish) laneFinish_ = *finish;
  lane_.retarget(shows ? 1000 : 0, t);
}

render::Strip Behaviour::strip(uint32_t t) const {
  render::Strip s;
  s.bare = bare_;
  if (bare_) return s;
  if (lane_.target())
    s = stripAt(t);
  else if (lane_.value(t))
    s = stripOf(laneModel_, laneNoApp_, laneFinishes_ ? &laneFinish_ : nullptr);
  s.opacity = lane_.value(t);
  return s;
}

render::CardShow Behaviour::cardShow(uint32_t t) const {
  render::CardShow show;
  const Model::CardIn& c = model_.card;
  // An invite is a Moment's too: it holds the screen as its reaction did.
  // So is a finished turn's name on its low sign, till it has dropped away.
  const bool screenFree = !noApp(t) && !held(t) && !faceDown_ && !reactionOn(t) && !signDue(t) && !goldOn(t) &&
                          (!done(t).shows() || done_.inRow) && !inviteShow(t).shows();
  show.on = c.on && screenFree;
  show.result = c.result, show.over = c.over, show.slot = c.slot;
  show.index = c.index, show.count = c.count, show.text = c.text, show.small = c.small, show.agent = c.agent;
  show.a = c.step, show.b = c.of;
  show.ms = t - cardAt_;
  // A show outranks both, under the same rules: its headline, and its
  // picture once the device has it (Device::cardShow).
  if (model_.show.on) {
    const Model::ShowIn& w = model_.show;
    show = render::CardShow{};
    show.on = screenFree;
    show.pic = 's', show.slot = w.slot, show.agent = w.agent, show.headline = w.headline, show.ms = t - cardAt_;
    show.next = w.next;
    return show;
  }
  // No card of words: the live picture of the work, under the same rules.
  if (!c.on && model_.pic.kind) {
    const Model::PicIn& p = model_.pic;
    show.on = screenFree;
    show.pic = p.kind, show.slot = p.slot, show.agent = p.agent, show.a = p.a, show.b = p.b, show.left = p.left;
    show.step = p.step, show.rows = p.rows;
    for (int i = 0; i < p.rows; ++i)
      show.file[i] = p.file[i], show.added[i] = p.added[i], show.removed[i] = p.removed[i];
  }
  return show;
}

// With no app, no `say` shows: it outranks the reactions.
const char* Behaviour::bubble(uint32_t t) const { return sayOn(t) && !noApp(t) ? say_.text : nullptr; }

const char* Behaviour::words(uint32_t t) const {
  return signOn(t) && sign_.low && sign_.key == say_.key ? nullptr : bubble(t);
}

const char* Behaviour::caption(uint32_t t) const {
  if (!reason_.text[0] || !within(t, reason_.at, reason_.ms) || noApp(t)) return nullptr;
  if (model_.attn && !reason_.reply) return nullptr;
  // A low sign and a finish's ticket have the lane's foot.
  if ((sign_.low && signOn(t)) || goldOn(t) || finishShown(t)) return nullptr;
  return reason_.text;
}

// ---- The invite --------------------------------------------------------------

bool Behaviour::inviteHolds(uint32_t key) const {
  const Invite& v = invite_;
  return key && v.key == key && v.stage >= Invite::kAhead && v.stage <= Invite::kShrug;
}

bool Behaviour::invites(uint32_t key) const { return inviteHolds(key); }
uint32_t Behaviour::posing() const { return invite_.stage == Invite::kPose ? invite_.key : 0; }

void Behaviour::endInvite(const char* did, uint32_t at, bool injected) {
  if (invite_.told) return;  // one end for one invite
  if (inviteEndCount_ == 2) inviteEnds_[0] = inviteEnds_[1], inviteEndCount_ = 1;
  InviteEnd& e = inviteEnds_[inviteEndCount_++];
  e = InviteEnd{};
  e.did = did;
  copyStr(e.skit, sizeof(e.skit), invite_.in.skit);
  e.touch = invite_.in.touch;
  e.ms = invite_.stage == Invite::kAhead ? 0 : at - invite_.poseAt;
  e.injected = injected;
}

bool Behaviour::takeInviteEnd(InviteEnd& e) {
  if (!inviteEndCount_) return false;
  e = inviteEnds_[0];
  inviteEnds_[0] = inviteEnds_[1];
  --inviteEndCount_;
  return true;
}

void Behaviour::followInvite(uint32_t t) {
  using render::InviteShow;
  Invite& v = invite_;
  for (;;) {
    const uint32_t missAt = v.poseAt + v.in.waitMs;
    switch (v.stage) {
      case Invite::kAhead:
        if (partsHold(v.key, t)) return;
        // The face is the invite's: a finished turn named leaves, as for
        // an animation.
        v.stage = Invite::kPose, v.poseAt = v.at = t;
        takeDown(t);
        return;
      case Invite::kPose:
        if (within(t, v.poseAt, v.in.waitMs)) return;
        endInvite("missed", missAt);
        v.stage = Invite::kShrug, v.at = missAt;
        continue;
      case Invite::kShrug:  // its reaction is over with it
        if (within(t, v.at, InviteShow::kShrugMs)) return;
        v.stage = Invite::kHeld, v.key = 0, v.at += InviteShow::kShrugMs;
        continue;
      case Invite::kHeld:
        if (within(t, missAt, kHeldMs)) return;
        v = Invite{};
        return;
      case Invite::kPayoff:
      case Invite::kLate:
        if (within(t, v.at, v.stage == Invite::kPayoff ? InviteShow::kPayoffMs : InviteShow::kLateMs)) return;
        v = Invite{};
        return;
      default: return;
    }
  }
}

bool Behaviour::inviteDue(uint32_t& at) const {
  using render::InviteShow;
  const Invite& v = invite_;
  const uint32_t missAt = v.poseAt + v.in.waitMs;
  switch (v.stage) {
    case Invite::kPose: at = missAt; return true;
    case Invite::kShrug: at = v.at + InviteShow::kShrugMs; return true;
    case Invite::kHeld: at = missAt + kHeldMs; return true;
    case Invite::kPayoff: at = v.at + InviteShow::kPayoffMs; return true;
    case Invite::kLate: at = v.at + InviteShow::kLateMs; return true;
    default: return false;
  }
}

void Behaviour::cutInvite(CutBy by, uint32_t t) {
  Invite& v = invite_;
  switch (v.stage) {
    case Invite::kAhead:
    case Invite::kPose:
      endInvite("cut", t);
      if (by != CutBy::kNone) cut(v.key, by);
      v = Invite{};
      break;
    case Invite::kPayoff:
    case Invite::kLate:
      if (by != CutBy::kNone && v.key) cut(v.key, by);
      v = Invite{};
      break;
    case Invite::kShrug:
      if (by != CutBy::kNone) cut(v.key, by);
      v.stage = Invite::kHeld, v.key = 0, v.at = t;
      break;
    default: break;
  }
}

// Its end goes now, before the kit's `ended` for its reaction, and it's
// over: whatever the newer reaction plays, it ends no more. It's let go of
// after the change, so that change doesn't hand its reaction back as done:
// that `ended` is the kit's cut, as the newer one plays.
void Behaviour::dropInvite(uint32_t t) {
  Invite& v = invite_;
  if ((v.stage == Invite::kAhead || v.stage == Invite::kPose) && !v.told) {
    change(t, [&] { endInvite("cut", t), v.told = true; });
    v = Invite{};
  }
}

// A touch of its kind, while it waits: answered, and the payoff at once.
// After a miss, while the shrug plays or the window is open: late, and
// Boop turns round into the payoff, its reaction over. Either takes the
// face from the board's own touch playing, or a Moment's animation, as a
// poke does. Not while something needs you, listening, face down, with no
// Mac.
bool Behaviour::inviteTouch(render::InviteTouch touch, uint32_t t, bool injected) {
  using render::InviteTouch;
  Invite& v = invite_;
  const bool waiting = v.stage == Invite::kPose, late = v.stage == Invite::kShrug || v.stage == Invite::kHeld;
  const bool pat =
      touch == InviteTouch::kTap && v.in.touch == InviteTouch::kStroke && v.in.pose == render::InvitePose::kBack;
  if (!(waiting || late) || (v.in.touch != touch && !pat) || noApp(t) || held(t) || faceDown_) return false;
  touchAlone(t);
  // One that takes more touches shrugs this one off, while it still waits:
  // its pose again from its start, and its wait with it. Held after a
  // miss it has got over most of it, and any touch of its kind pays off.
  if (waiting && v.left > 1) {
    change(t, [&] { --v.left, v.poseAt = v.at = t; });
    return true;
  }
  change(t, [&] {
    endInvite(waiting ? "answered" : "late", t, injected);
    v.stage = waiting ? Invite::kPayoff : Invite::kLate, v.at = t;
    if (late) v.key = 0;
    if (reactionOn(t)) cut(reaction_.key, CutBy::kTap), reaction_.anim = render::SceneState::kNone;
    // Its word, as the payoff starts: after the turn round, when late.
    if (v.in.say >= 0) sayPayoff(v.in.say, t + (late ? render::InviteShow::kTurnMs : 0));
  });
  return true;
}

render::InviteShow Behaviour::inviteShow(uint32_t t) const {
  using render::InviteShow;
  InviteShow s;
  const Invite& v = invite_;
  if (noApp(t)) return s;
  switch (v.stage) {
    case Invite::kPose: s.phase = InviteShow::kPose, s.ms = t - v.poseAt; break;
    case Invite::kPayoff: s.phase = InviteShow::kPayoff, s.ms = t - v.at; break;
    case Invite::kShrug: s.phase = InviteShow::kShrug, s.ms = t - v.at; break;
    case Invite::kLate: s.phase = InviteShow::kLate, s.ms = t - v.at; break;
    case Invite::kHeld:
      // Unseen while it couldn't be answered, or Boop is asleep.
      if (held(t) || faceDown_ || model_.base == render::SceneState::kAsleep) return s;
      s.phase = InviteShow::kHeld, s.ms = t - v.at;
      break;
    default: return s;
  }
  s.pose = v.in.pose, s.payoff = v.in.payoff, s.touch = v.in.touch, s.xp = v.in.xp;
  s.spoken = v.in.say >= 0;
  s.shrugs = uint8_t(v.in.times > v.left ? v.in.times - v.left : 0);
  s.label = v.in.label[0] ? v.in.label : nullptr;
  return s;
}

const char* Behaviour::inviteStage(uint32_t t, uint32_t& poseMs) const {
  static constexpr const char* kStages[] = {nullptr, "ahead", "pose", "payoff", "shrug", "held", "late"};
  const Invite& v = invite_;
  poseMs = v.stage == Invite::kAhead ? 0 : t - v.poseAt;
  return kStages[v.stage];
}

void Behaviour::signGoes(uint32_t at) {
  gone_ = sign_;
  goneAt_ = at;
}

render::SignShow Behaviour::sign(uint32_t t) const {
  render::SignShow s;
  if (noApp(t)) return s;
  if (goldOn(t) && !model_.attn)
    s.gold = gold_.text, s.goldMs = t - gold_.at, s.goldLeftMs = int32_t(gold_.at + gold_.ms - t),
    s.goldMark = gold_.mark;
  if (model_.attn && !(signOn(t) ? sign_ : gone_).reply) return s;
  if (signOn(t)) {
    s.text = sign_.text, s.ms = t - sign_.at, s.low = sign_.low, s.xp = sign_.xp;
    if (sign_.low) s.leftMs = int32_t(sign_.at + sign_.ms - t);
  } else if (gone_.text[0] && !gone_.low && within(t, goneAt_, render::rig::kFadeMs)) {  // a low one has fallen away
    s.text = gone_.text, s.ms = t - gone_.at;
    s.opacity = 1000 - render::ease1000(int(t - goneAt_), int(render::rig::kFadeMs));
  }
  return s;
}

bool Behaviour::sayAhead(uint32_t t) const { return sayDue(t) && !sayOn(t); }

render::SceneState Behaviour::reaction(uint32_t t, uint32_t& left) const {
  if (!reactionOn(t)) {
    left = 0;
    return render::SceneState::kNone;
  }
  left = reaction_.at + reaction_.ms - t;
  return reaction_.anim;
}

bool Behaviour::speaking(uint32_t t) const { return sayOn(t) && within(t, say_.at, say_.speakMs); }

}  // namespace app
