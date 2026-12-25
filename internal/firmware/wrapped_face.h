// A face for the engine's tests: the stub face (stub_face.h), which it
// passes everything on to, and on top what a test needs that the stub
// face hasn't: the context it was last synced to (FaceContext), and an
// agents' drawer as the gel's works, rows kRowH tall from canvas y kRowsTop
// down, its close button above them on the right, pulled kTravel canvas px
// from shut to open; with `native`, a
// face that draws natively, as the gel does, drawing nothing at all; and
// with `invites`, one that draws invites, as the gel does; and the strip
// it last drew, for a test to read. The gel's own
// drawer and invites are tested with its pack.
#pragma once
#include <memory>

#include "render/face.h"
#include "stub_face.h"

namespace testface {

struct WrappedFace : render::Face {
  static constexpr int kRowsTop = 40, kRowH = 30, kTravel = 160;
  std::unique_ptr<render::Face> f = std::make_unique<StubFace>();
  render::FaceContext context;  // the last sync's
  bool drawers = true;          // it has a drawer
  bool native = false;          // it draws natively, and draws nothing
  bool invites = false;         // it draws invites (render::InviteShow)
  bool lines = false;           // it holds a low sign, as the gel does

  const char* name() const override { return f->name(); }
  bool drawsNative() const override { return native || f->drawsNative(); }
  const void* assets(size_t& bytes) const override { return f->assets(bytes); }
  void readAssetsFrom(const void* copy) override { f->readAssetsFrom(copy); }
  const voice::EffectClips& clips() const override { return f->clips(); }
  voice::FxEvent reminder() const override { return f->reminder(); }
  void reset(uint32_t t, linkkit::Rng& rng) override { f->reset(t, rng); }
  void seed(uint32_t s) override { f->seed(s); }
  void sync(const render::FaceSource& source, const render::FaceContext& c, uint32_t t) override {
    context = c;
    f->sync(source, c, t);
  }
  void rewind(uint32_t t, linkkit::Rng& rng) override { f->rewind(t, rng); }
  bool nextDue(uint32_t from, uint32_t to, uint32_t& at) override { return f->nextDue(from, to, at); }
  void step(uint32_t t, linkkit::Rng& rng) override { f->step(t, rng); }
  void alert(uint32_t t, bool replacing) override { f->alert(t, replacing); }
  uint8_t lookVariant() const override { return f->lookVariant(); }
  void newLook() override { f->newLook(); }
  bool showLookVariant(uint8_t v) override { return f->showLookVariant(v); }
  bool playPastime(const char* name, uint32_t t) override { return f->playPastime(name, t); }
  bool playClip(const char* name, uint32_t t) override { return f->playClip(name, t); }
  bool motionRule(const char* rule, bool on) override { return f->motionRule(rule, on); }
  void watch(const render::Stream* stream) override { f->watch(stream); }
  // With `lifted`, the body reaches the top of the screen, as a lifted
  // one's crown does.
  bool lifted = false;
  bool bodyAt(int x, int y) const override {
    return f->bodyAt(x, y) ||
           (lifted && x >= StubFace::kBodyX0 && x < StubFace::kBodyX1 && y >= 0 && y < StubFace::kBodyY1);
  }
  int barTop() const override { return f->barTop(); }
  int rowAt(const render::Strip& s, int x, int y) const override { return f->rowAt(s, x, y); }
  int swiped = 0, pressed = kRowNone;  // as the last frame was told
  void swipe(int dx) override { f->swipe(swiped = dx); }
  void press(int what) override { f->press(pressed = what); }
  void finger(bool down, int x, int y) override { f->finger(down, x, y); }
  void letGo(int vx, int vy) override { f->letGo(vx, vy); }
  bool drawsInvites() const override { return invites || f->drawsInvites(); }
  bool holdsUpFinish() const override { return lines; }

  bool hasDrawer() const override { return drawers; }
  // The device's drawer, as it last set it, and the strip it last drew.
  const render::Drawer* drawn = nullptr;
  render::Strip strip;
  void drawer(const render::Drawer* d) override { drawn = d; }
  // A card held across canvas y kCardTop to kCardBottom, while it's on.
  static constexpr int kCardTop = 150, kCardBottom = 200;
  bool carded = false;
  void card(const render::CardShow& c) override { carded = c.on; }
  bool cardAt(int, int y) const override { return carded && y >= kCardTop && y < kCardBottom; }
  // Its x: the first of it, from kCardCloseX across.
  static constexpr int kCardCloseX = 260;
  bool cardCloseAt(int x, int y) const override { return cardAt(x, y) && x >= kCardCloseX && y < kCardTop + 20; }
  int drawerTravel() const override { return kTravel; }
  int drawerRow(const render::Drawer& d, int x, int y) const override {
    (void)x;  // where its rows are open, however open it is: the device decides when they count
    if (y < kRowsTop) return -1;
    const int row = (y - kRowsTop) / kRowH;
    return row < d.total() ? row : -1;
  }
  void drawerShown(const render::Drawer& d, int& first, int& last) const override { first = 0, last = d.total() - 1; }
  // The open list's close button: above its rows, from kCloseX across.
  static constexpr int kCloseX = 260;
  bool listCloseAt(const render::Drawer&, int x, int y) const override { return y < kRowsTop && x >= kCloseX; }

  uint8_t pick(render::SceneState anim, render::Mood mood, int wanted, render::Outcome outcome, linkkit::Rng& rng,
               int loops) const override {
    return f->pick(anim, mood, wanted, outcome, rng, loops);
  }
  void started(render::SceneState anim, render::Mood mood, uint8_t variant, render::Outcome outcome) override {
    f->started(anim, mood, variant, outcome);
  }
  int plays(render::SceneState anim, uint8_t variant, int loops) const override {
    return f->plays(anim, variant, loops);
  }
  int variants(render::Mood mood, render::SceneState state) const override { return f->variants(mood, state); }
  uint32_t loopMs(render::Mood mood, render::SceneState state, int variant) const override {
    return f->loopMs(mood, state, variant);
  }
  render::Outcome outcome(render::Mood mood, render::SceneState state, int variant,
                          render::Outcome requested) const override {
    return f->outcome(mood, state, variant, requested);
  }
  uint32_t voiceMs(render::Mood mood, render::SceneState state, int variant) const override {
    return f->voiceMs(mood, state, variant);
  }
  uint32_t holdMs(render::Mood mood, int loops, uint32_t t) const override { return f->holdMs(mood, loops, t); }
  uint32_t designMs(uint32_t t) const override { return f->designMs(t); }
  bool blinking(uint32_t t) const override { return f->blinking(t); }
  render::SceneShow show(uint32_t t, bool mouthOpen, int dy) const override { return f->show(t, mouthOpen, dy); }
  bool draw(render::Canvas& canvas, render::Surface* native, const render::SceneShow& show, uint32_t t,
            const char* bubble, const char* caption, const render::SignShow& sign, const render::DoneShow& done,
            const render::Strip& strip, bool dirty) override {
    this->strip = strip;
    if (this->native) return true;
    return f->draw(canvas, native, show, t, bubble, caption, sign, done, strip, dirty);
  }
  int cues(uint32_t t, bool shown, voice::FxEvent* out, bool& changed) override {
    return f->cues(t, shown, out, changed);
  }
};

}  // namespace testface
