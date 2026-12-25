// Boop on LinkKit: the app the kit calls (linkkit/device/src/linkkit/kit.h).
// It reads Boop's `state` and `do` args, says when a
// reaction may play and when it rests or ends, recognises gestures, plays
// the voice and draws. What Boop does is decided by Behaviour. Pure C++:
// the board and the simulator run the same code behind a small Hal.
#pragma once
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <memory>

#include "app/behaviour.h"
#include "app/gesture.h"
#include "app/motion_gesture.h"
#include "app/touch_gesture.h"
#include "app/latency.h"
#include "linkkit/kit.h"
#include "render/types.h"
#include "render/canvas.h"
#include "render/push.h"
#include "render/screens.h"
#include "voice/effects.h"
#include "voice/player.h"
#include "voice/stream.h"

namespace app {

// Boop's names on the wire: hello.app, the Bluetooth name
// Boop-XXXX, and the device id b00p-xxxx.
constexpr const char* kAppName = "boop";
constexpr const char* kBleNamePrefix = "Boop";
constexpr const char* kIdPrefix = "b00p";
// The permanent ID in `hello` where there's no Bluetooth
// MAC to take it from: the simulator and the tests.
constexpr const char* kDefaultDeviceId = "b00p-0000";

// What the sound output did (dbg.state `audio.out`): `say`s finished
// (`lines`), and the last one's timeline as planned, as rendered and as the
// DAC took it.
struct AudioOut {
  bool ready = false;  // there's a DAC and it started
  bool playing = false;
  uint32_t lines = 0;
  int take = -1;        // the last `say`'s first take (voice/player.h)
  uint32_t planMs = 0;  // the `say`'s length
  uint32_t outMs = 0;   // samples rendered, at 22.05 kHz
  uint32_t wallMs = 0;  // time the DAC took to play them; 0 where there's no DAC
  bool cut = false;     // stopped early (hushed or replaced)
  uint32_t errors = 0;  // DAC writes that timed out
};

// What Boop needs from the platform, on top of the kit's. Defaults suit
// the simulator.
struct Hal : linkkit::Platform {
  const char* deviceId() override { return kDefaultDeviceId; }
  virtual bool bootDown() { return false; }
  // A physical touch, in screen coordinates. False when nothing's pressed.
  virtual bool touch(int& x, int& y) {
    (void)x, (void)y;
    return false;
  }
  virtual void touchRaw(int& x, int& y, int& z, bool& irq) { x = y = z = 0, irq = false; }
  // True once after the panel itself said the finger lifted, so a touch
  // ends at once rather than after Device::kTouchReleaseMs; and how many
  // such lifts it has said (dbg.state's touch.lifts).
  virtual bool touchLifted() { return false; }
  virtual uint32_t touchLifts() { return 0; }
  virtual void setBacklight(uint8_t level) { (void)level; }
  // The motion sensor's reading in milli-g (z out of the screen), if the
  // board has one; false for none.
  virtual bool motion(int& ax, int& ay, int& az) {
    (void)ax, (void)ay, (void)az;
    return false;
  }
  // The panel's own pixels, landscape, for a face that draws natively
  // (render::Face::drawsNative), and its rounded corners. The simulator's
  // is the AMOLED's.
  // Such a face gets two surfaces of it (render::SurfacePair).
  virtual render::Size nativeSize() { return {502, 410, 110}; }
  virtual void* allocateSurface(size_t bytes) { return std::calloc(1, bytes); }
  virtual void releaseSurface(void* p) { std::free(p); }
  // A copy of read-only data, kept for good, where it's quicker to read
  // than where it's linked; none where there isn't such a place (the
  // simulator's).
  virtual const void* quickerCopy(const void* data, size_t bytes) { return (void)data, (void)bytes, nullptr; }
  virtual uint32_t heapFree() { return 0; }
  virtual uint32_t heapMin() { return 0; }
  virtual bool ampOn() { return false; }
  // Sound. The board plays on the DAC; the default drops it.
  virtual void say(const voice::Say& l) { (void)l; }
  virtual void hush() {}
  // The face's sound effects: one to play now, and stopping
  // every one playing.
  virtual void effect(const voice::Effect& e) { (void)e; }
  virtual void stopEffects() {}
  virtual AudioOut audioOut() { return {}; }
  // The Mac's speech as it comes (voice/stream.h); none where there's no
  // sound to play it on (the simulator), so the board's hello names no
  // stream and the Mac speaks itself.
  virtual voice::Stream* stream() { return nullptr; }
  // The microSD card that holds the voice file, for dbg.ping's `card`;
  // the simulator's is a file.
  virtual const char* cardState() { return "none"; }
  // Copying a new voice file onto the card over USB (`dbg.card`):
  // a file begun afresh, or kept to go on where an earlier copy
  // stopped, then appended to, then checked against its size and CRC-32
  // and swapped in for the voice file, which reopens. `have` is how many bytes
  // it holds. With no card they fail, and `why` says so.
  virtual bool copyBegin(bool keep, uint32_t& have, const char*& why) {
    (void)keep, have = 0, why = "no card";
    return false;
  }
  virtual bool copyAppend(const uint8_t* d, size_t n, uint32_t& have) {
    (void)d, (void)n, have = 0;
    return false;
  }
  virtual bool copyEnd(uint32_t size, uint32_t crc, const char*& why) {
    (void)size, (void)crc, why = "no card";
    return false;
  }
  virtual const char* gitSha() = 0;
  // Why the board last restarted, in a word, for hello's `reset`: power,
  // button, software, panic, watchdog, brownout, sleep, usb or other.
  virtual const char* resetReason() { return "power"; }
  // Which board it is, by its env's name (amoled206), for hello's
  // `board`; empty for none (the simulator, tests), which says nothing.
  virtual const char* boardName() { return ""; }
};

class Device : public linkkit::App {
 public:
  // A panel touch ends after this long without contact, in real ms.
  static constexpr uint32_t kTouchReleaseMs = 50;
  // The gesture a finger held on the needs-you screen sends (`ev gesture`),
  // with the number of the request the screen showed as the touch began
  // (`data.attn`, the state's `attn.id`): the Mac stops showing that
  // request if it still shows, and the board plays nothing.
  static constexpr const char* kDismissGesture = "dismiss";
  // A touch off the body that travelled (TouchGesture::travelled), by its
  // name in dbg.state's touch.last: with several agents it switches to the
  // next, and with one it does nothing.
  static constexpr const char* kSwipeGesture = "swipe";
  // The gesture a finger the face leaned into sends as it lets go: care, like
  // a stroke, and it opens or dismisses nothing.
  static constexpr const char* kLeanGesture = "lean";
  // The agents' drawer (render/drawer.h), on a face that has one: a finger
  // that starts on the strip and goes up pulls it open, and the board
  // tells the Mac (`ev drawer`, `did` "open"), which sends the rows in its
  // states (`list`) until it hears "closed"; it says "open" again every
  // kDrawerSayMs while open, sooner (kDrawerAskMs) while no list has come,
  // so a Mac that started since hears of it. A tap on a row sends "pick"
  // with the row's `id`, the Mac's number for the session, which the Mac
  // opens; the drawer shuts then, as Boop hands it over. A finger pulls it
  // shut, BOOT shuts it (pressed, when it does nothing else, or held to
  // talk), so do the Mac's `listening`, a new needs-you and the Mac going
  // (no app), and it shuts itself kDrawerShutMs after the last touch. With
  // no sessions to list, a finger up the strip is the face's.
  // A reaction that asks for it (`show` "drawer", an answer about every
  // agent) opens it kShowDrawerMs after it starts, once its sign has been
  // read, unless a finger or BOOT came first or a request shows; it shuts
  // itself as after a touch.
  // With more sessions than the glass shows, a finger up or down the open
  // drawer scrolls its rows instead (down, only while the first row is
  // scrolled off: else it pulls the drawer shut), gliding on as it lets go, kDrawerGlideMs at
  // most, and springing back from past either end. The Mac sends only a
  // window of the rows, so as they scroll the board asks for the rows from
  // the first that shows ("open" with `data.from`), again after
  // kDrawerReaskMs while they haven't come.
  static constexpr const char* kDrawerEvent = "drawer";
  static constexpr uint32_t kDrawerShutMs = 15000, kDrawerSayMs = 10000, kDrawerAskMs = 2000;
  static constexpr uint32_t kDrawerGlideMs = 600, kDrawerReaskMs = 1000, kShowDrawerMs = 1500;
  // How long it springs open or shut, past the end and back; and how far a
  // finger goes (canvas px) before it pulls the drawer rather than taps.
  // The same distance, either way, makes a touch on its rows a drag, which
  // picks none. Shut, a touch in the bar (Face::barTop) that goes that far,
  // either way, is decided by it: further across than up, a swipe between
  // agents to its end, the drawer staying shut; else a pull.
  static constexpr uint32_t kDrawerMs = 380;
  static constexpr int kDrawerPullPx = 22;
  // A touch on the card that travels this far across, and further across
  // than up or down, is a swipe to the next card; less is a tap on it.
  static constexpr int kCardSwipePx = 28;
  // On the needs-you screen a touch shorter than this, and inside a hold's
  // spot, is the tap that opens the thread; a longer one is a hold let go
  // early, and sends nothing.
  static constexpr uint32_t kNeedsYouTapMs = 300;
  // While a finish shows a touch shorter than this is a tap, whatever its
  // path made it: it opens the thread. A longer one stays a stroke.
  static constexpr uint32_t kBriefOnFinishMs = 400;
  // A reaction rests this long after its `say` and bubble,
  // so the next one, the brain's or a rule's, doesn't follow it at once:
  // the same pause the Mac left between them before the device had the queue.
  static constexpr uint32_t kReactGapMs = 500;

  // `pixels` is the kWidth × kHeight canvas buffer, allocated by the
  // caller, or null for a face that draws natively: it gets one only if
  // dbg.pattern asks (Hal::allocateSurface). A linkkit::Kit made with this
  // app then drives it.
  Device(Hal& hal, uint8_t* pixels);
  // The same with the face given, rather than the build's (render::makeFace).
  Device(Hal& hal, uint8_t* pixels, std::unique_ptr<render::Face> face);
  ~Device() override;
  // The native surfaces the face draws into alternately, whose frames the
  // board presents instead of the canvas; null when the
  // face draws the canvas.
  render::SurfacePair* frames() { return native_ && native_->ready() ? native_.get() : nullptr; }
  // The newest native frame: what is, or is about to be, on the panel.
  render::Surface* surface() {
    auto* f = frames();
    return f ? &f->newest() : nullptr;
  }
  // False when the face draws natively and its surfaces couldn't be had.
  bool ready() const { return !b_.face().drawsNative() || (native_ && native_->ready()); }
  // BOOP_GEL_PROFILE builds: the face's stage timings as a line of text.
  int profile(char* out, size_t n, uint32_t frames) { return b_.face().profile(out, n, frames); }
  // What the face is doing to pass the time now (Face::passing), or null.
  const char* words() const { return b_.face().words(); }  // what it holds up (Face::words), or null
  const char* passing() { return b_.face().passing(kit().now()); }
  // Boop is all there is on the screen: no card in its hands, no list
  // over it. For a window that shows Boop close up, and all of it then.
  // It draws Boop and what it's at alone (render::Strip::bare): the Mac's
  // own window says the rest in words of its own.
  void bare(bool on) { b_.bare(on); }
  bool alone() const { return !cardShow(kit().now()).on && drawerOpen(kit().now()) <= 0; }
  // The face, for tests and tools that read what it's drawing.
  render::Face& face() { return b_.face(); }
  // The same builds: each latency's p95 and max as ` press_ms=P/M …`
  // fields for the board's own line.
  int latencyFields(char* out, size_t n) const;

  // True once after each redraw: the board sends that frame, and the
  // frames drawn since the last one go as one (Latency::handed).
  bool takeFrame() {
    bool f = frame_;
    frame_ = false;
    if (f) latency_.handed();
    return f;
  }
  // The oldest frame taken is on the panel, at real time `ms`: at once
  // where the push is synchronous, when the push task has sent it on the
  // AMOLED (board::displayShown).
  void shown(uint32_t ms) { latency_.shown(ms); }
  // The board drew and pushed a frame, taking this many microseconds for
  // each (dbg.ping `fps`, `draw_us`, `push_us`). A native frame is sent
  // while the next is drawn: its push is the last one sent.
  void noteFrame(uint32_t drawUs, uint32_t pushUs) { drawUs_ = drawUs, pushUs_ = pushUs, ++frames_; }
  render::Canvas& canvas() { return canvas_; }

  // linkkit::App
  const char* name() const override { return kAppName; }
  int does(const char* const*& names) const override;
  void hello(JsonObject extra) override;
  // A host greeted anew (a new link, or the Mac relaunched): the Moments
  // still waiting that came on its link were the last host's, so they end
  // skipped ("new_host"); the one playing plays on. Lying face down, the board
  // tells it so again (tellWayUp).
  void greeted(linkkit::Link link) override;
  void begin() override;
  void onState(JsonObjectConst state, uint32_t t) override;
  const char* refuse(const linkkit::Do& c, uint32_t t) override;
  void onDo(const linkkit::Do& c, uint32_t t) override;
  void advance(uint32_t t) override;
  bool nextDue(uint32_t from, uint32_t to, uint32_t& at) override;
  void tick(uint32_t t) override;
  bool debug(const char* type, JsonObjectConst msg, linkkit::Link from) override;
  void ping(JsonObject reply) override;
  void state(JsonObject reply, uint32_t t) override;
  void reset() override;
  bool shot(linkkit::Shot& s, uint32_t t) override;
  // A show's picture, the Mac's blob (linkkit/SPEC.md §3): kept in a room
  // of kShowBytes taken once (Hal::allocateSurface), the latest whole one
  // drawn while the `state`'s show names its id.
  static constexpr size_t kShowBytes = 12 * 1024;
  uint8_t* blobRoom(int32_t id, size_t size) override;
  void onBlob(int32_t id, size_t size, uint32_t t) override;
  // The card the behaviour shows, with the show's picture when it has come.
  render::CardShow cardShow(uint32_t t) const;
  // The Mac's speech (linkkit/SPEC.md §3, `stream`), on the channel
  // "voice": IMA ADPCM blocks, one a part, that play as they come.
  static constexpr const char* kVoiceChannel = "voice";
  int streams(const char* const*& names) const override;
  bool streamOpen(const linkkit::StreamOpen& s, uint32_t t) override;
  void streamPart(int32_t id, const uint8_t* data, size_t n, uint32_t t) override;
  void streamClose(int32_t id, bool cut, uint32_t t) override;

 private:
  struct LastInput {
    const char* k = nullptr;
    uint32_t at = 0;
    int x = -1, y = -1;
  };
  // Everything keyed to the clock or to an input in progress, which
  // reset() starts again whole (`live_ = {}`), so a scenario starts from the
  // same place on the board and in the simulator.
  struct Live {
    // The reaction refuse() last parsed (ReactionIn::key is its key), for
    // onDo, which follows at once: parsing again would pick its variation
    // again.
    ReactionIn parsed;
    // The rest of the reaction playing: a `react` rests kReactGapMs after
    // its `say` and bubble have played, restKey at restAt; 0 when none is
    // due.
    uint32_t restKey = 0;
    uint32_t restAt = 0;
    bool pattern = false;  // dbg.pattern until the next state
    int patternFill = -1;  // a solid dbg.pattern screen, or -1
    uint32_t drawnT = 0;   // the time of the last frame
    // Injected input, held until the clock passes `until`.
    bool injPress = false;
    uint32_t injPressUntil = 0;
    bool injTouch = false;
    uint32_t injTouchUntil = 0, injTouchFrom = 0;
    int injX = 0, injY = 0, injToX = 0, injToY = 0;  // a dbg.touch moves from x, y to to_x, to_y
    // The motion sensor's reading dbg.imu holds, in place of the board's.
    bool injMotion = false;
    int injAx = 0, injAy = 0, injAz = 1000;
    // BOOT's press, what the touch in progress traces, and what the motion
    // sensor feels, read every kMotionMs.
    ButtonGesture boot;
    TouchGesture touchPath;
    MotionGesture motion;
    Tilt tilt;
    uint32_t motionAt = 0;
    bool bootInjected = false;  // the BOOT press in progress is dbg.press's
    // The touch in progress, last in contact at real time touchSeenReal.
    bool touchDown = false;
    bool touchInjected = false;  // it's dbg.touch's, not the panel's
    // It began on the needs-you screen, showing request touchAttnId (0 when the
    // Mac sent no number), and its hold has dismissed it.
    bool touchOnNeedsYou = false, touchDismissed = false;
    uint32_t touchAttnId = 0;
    // It sends nothing as it lets go: the drawer it was on shut under it.
    bool touchSpent = false;
    uint32_t touchSeenReal = 0;
    bool touchLeant = false;  // this touch's finger had the face lean into it
    // It began on the body (Face::bodyAt): Boop's to feel. One that began off
    // it is the screen's, and the face neither follows nor dips for it.
    bool touchOnBody = false;
    // It began in the bar (Face::barTop); and its first travel, there or
    // anywhere off the body, made it a swipe between agents (swiping), now
    // swipeDx canvas px across while the screen follows one of several.
    bool touchInBar = false, swiping = false;
    int swipeDx = 0;
    // What it began on, outside the list (Face::rowAt): an agent in the row,
    // "+N" (Face::kRowMore), the top line (Face::kRowHead) or none; and the
    // Mac's number for that agent, or for the front one under the top line.
    // A tap there is the row's, whatever states come before it lets go.
    int rowDown = render::Face::kRowNone;
    uint32_t rowDownId = 0;
    // It's the last touch's press, bounced (TouchGesture::bounce): it lets go
    // saying nothing, as the first said what it was. Only the drawer, which
    // the finger holds, still answers it.
    bool touchBounce = false;
    int touchBounces = 0;  // how many of those since the finger last rested (TouchGesture::kJabRestMs)
    render::Face::Lean lean = render::Face::Lean::kNone;  // how far, this pass (dbg.state)
    // The last touch to let go: its path on the canvas, whether it began on
    // the body and what it was (`dbg.state`'s touch.last, to check the
    // panel's axes and speeds by).
    TouchGesture::Path lastTouch;
    const char* lastTouchWas = nullptr;
    bool lastTouchOnBody = false;
    uint32_t lastTouchUp = 0;  // when it let go, on the device's clock
    // The agents' drawer: springing from drawerFrom to drawerTo (0 or
    // 1000) since drawerAt, or else under a finger (drawerPulling) at
    // drawerPulled, pulled from drawerGrabbed where it was as the touch
    // began; a touch that may pull it (drawerTouch). Last touched at
    // drawerTouchedAt; it said "open" last at drawerSaidAt, the injected
    // input's to USB alone (drawerInjected); the row it picked lights as
    // it shuts.
    int drawerFrom = 0, drawerTo = 0;
    uint32_t drawerAt = 0;
    bool drawerTouch = false, drawerPulling = false;
    // A touch that began on the card Boop holds: the card's alone. It moves
    // no face, and lets go as a swipe to the next card or a tap that opens it.
    bool cardTouch = false;
    // The way it went before it was a pull (kDrawerPullPx, up or down) moves
    // nothing: the drawer follows from there.
    int drawerGrabbed = 0, drawerPulled = 0, drawerSlack = 0;
    uint32_t drawerTouchedAt = 0, drawerSaidAt = 0;
    bool drawerInjected = false, drawerToldOpen = false;
    int drawerPicked = -1;
    // The session under a finger that went down on the open drawer, 0 for
    // none; and the needs-yous (Behaviour::alerts) the drawer has seen.
    uint32_t drawerDownId = 0, alertsSeen = 0;
    // A reaction asked for the drawer, to open at showDrawerAt.
    bool showDrawer = false;
    uint32_t showDrawerAt = 0;
    // Its rows' scroll, canvas px: under a finger (scrolling) at scrolled,
    // moved from scrollGrabbed; else gliding from scrollFrom to scrollTo
    // since scrollAt. A touch that stopped a glide (scrollCaught) picks
    // nothing. The first row it last asked the Mac for, and when.
    bool scrolling = false, scrollCaught = false;
    int scrollGrabbed = 0, scrolled = 0, scrollFrom = 0, scrollTo = 0;
    uint32_t scrollAt = 0;
    int drawerAsked = 0;
    uint32_t drawerAskedAt = 0;
    // The reaction (Behaviour::reactionSeq) whose `say` has started or been
    // dropped: a newer one's starts when its bubble shows.
    uint32_t saidSeq = 0;
    LastInput last;
  };
  friend struct ReactionReader;  // the firmware's tests read a `do` through it
  ReactionIn parse(const linkkit::Do& c, uint32_t t);
  void drain();  // Behaviour's end of the reaction it played, to the kit
  void input(const char* k, uint32_t t, int x = -1, int y = -1);
  // A tap, from BOOT or the panel; `was` is what else the path would have made it.
  void tell(const char* event, const char* did, const char* data, uint32_t t, bool injected);
  // Tells the Mac which way up the board lies, if it missed the turn-over.
  void tellWayUp(uint32_t t);
  void tapped(uint32_t t, bool injected, bool button, const char* was = nullptr);
  // A gesture the board reacts to itself, then tells the Mac (`ev gesture`,
  // `did` its name); `facedown` plays nothing.
  void gestured(render::Gesture g, uint32_t t, bool injected);
  void touchedElsewhere(JsonObjectConst touch, uint32_t t);
  // A finger at rest: how far the face leans into it this pass, and the touch
  // it leaned into, let go.
  void followLean(bool touching, uint32_t t);
  void leaned(uint32_t t, bool injected);
  // A touch let go as `kind` (a gesture `g`): true when it was the invite's.
  bool invited(TouchGesture::Kind kind, render::Gesture g, uint32_t t, bool injected);
  void readMotion(uint32_t t);
  // Whether the needs-you screen shows: something needs you, and the
  // app is there to say so.
  bool needsYouShows(uint32_t t) const;
  // Whether the Mac has any sessions, which the drawer would list.
  bool hasSessions() const;
  void readInputs(uint32_t t);
  void render(uint32_t t);
  void hush();
  bool startSay(uint32_t t);
  void playEffect(const voice::FxEvent& cue);
  // The Mac's speech: the stream played reported to the kit (Kit::streamDone)
  // with its figures, and the mouth following it.
  void followSpeech();
  void reportSpeech();
  void followSound(uint32_t t);
  // dbg.state's `screen`: the test pattern, no app, needs you or the face.
  const char* screenName(uint32_t t) const;
  // How far open the agents' drawer is at t (render::Drawer::open); it
  // springs toward `to` (0 or 1000) from where it is, telling the Mac as it
  // opens or shuts; and what the Mac and the clock want of it each tick.
  int drawerOpen(uint32_t t) const;
  void moveDrawer(int to, uint32_t t, bool injected);
  void tendDrawer(uint32_t t);
  void sayDrawer(const char* did, const char* data, uint32_t t);
  // "open", asking for the rows from session `from` (the first, on the
  // drawer's first "open").
  void sayOpen(int from, uint32_t t);
  // Its rows' scroll at t, and a glide from where it is to `to`.
  int drawerScroll(uint32_t t) const;
  void glideDrawer(int to, uint32_t t);
  // drawer_, as it is at t.
  void makeDrawer(uint32_t t);
  // A finger `across` canvas px from where it began, off the body: how far
  // the agent the screen follows goes with it (Face::swipe); and what it
  // presses, before it's a tap (Face::press).
  void followSwipe(int across);
  int pressed() const;
  // A touch on it that let go: a pull's end, a scroll's, or a tap on a
  // row or beside them.
  void letGoDrawer(uint32_t t, int vy);
  void letGoScroll(uint32_t t, int vy);
  void tapDrawer(int x, int y, uint32_t t);
  // A tap on what the touch began on outside the list (rowDown): an agent
  // in the row, "+N" or the top line.
  void tapRow(uint32_t t);

  Hal& hal_;
  // The show's picture (blobRoom): its room, and the id and length of the
  // one in it, 0 while none is whole.
  uint8_t* showRoom_ = nullptr;
  int32_t showId_ = 0;
  size_t showSize_ = 0;
  render::Canvas canvas_;
  // dbg.pattern's canvas, had from the Hal for a face that draws natively.
  bool ownsCanvas_ = false;
  // Made by the constructor only when the face draws natively, so a face
  // that draws the canvas (the tests') spends no RAM on them.
  std::unique_ptr<render::SurfacePair> native_;
  Behaviour b_;
  Live live_;
  // The drawer the face draws, made up each frame (render).
  render::Drawer drawer_;
  static constexpr uint32_t kMotionMs = 20;

  // "No app" showing at the last tick, under no pattern: when it starts
  // with no message, so the frame isn't otherwise dirty.
  bool noApp_ = false;
  uint32_t drawnReal_ = 0;  // the real time the last frame was drawn
  bool dirty_ = true;
  int64_t elsewhere_ = -1;     // the last touch Boop felt in another window, by number; -1 before the first state
  bool toldFaceDown_ = false;  // what the Mac was last told of face down
  bool frame_ = false;
  // Frames pushed (noteFrame): counted over each real second into fps_.
  uint32_t frames_ = 0, fpsSinceReal_ = 0, fps_ = 0;
  uint32_t drawUs_ = 0, pushUs_ = 0;

  bool saying_ = false;  // a `say` is playing
  // The Mac's speech coming in: the kit's id for it, its number in the
  // stream (voice/stream.h), how fast it plays, its whole length and what
  // has come, when it opened; whether it may start, has ended, and the
  // sound's figures once it has played. Blocks the ring had no room for
  // are `full`.
  struct Speech {
    int32_t id = 0;
    uint32_t gen = 0;
    uint32_t bytesPerSec = 0, size = 0, got = 0, full = 0;
    uint32_t openReal = 0;
    bool went = false, closed = false, played = false;
    voice::Stream::Played figures;
  } speech_;
  uint32_t speeches_ = 0;  // streams played since boot (dbg.state)
  voice::Stream::Played lastSpeech_;
  bool speechMouth_ = false;
  // The face's sound effects: its timeline, and the effects handed to the
  // Hal since boot, the last by its clip (dbg.state `audio.fx`).
  uint32_t fxSent_ = 0;
  int fxLast_ = -1;

  // From each input or message to the frame that shows it (dbg.latency).
  Latency latency_;
  uint8_t backlight_ = 255;
};

}  // namespace app
