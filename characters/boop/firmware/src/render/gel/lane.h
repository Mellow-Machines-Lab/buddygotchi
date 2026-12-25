// The host's lane under the gel and the lines over the stage: the top line
// (the front agent and what it does now), and under the desk the title and
// the row of the other agents (render/gel/row.h), or the bubble while a
// line plays, or the caption; drawn at the panel's own size, by coverage
// like the rest of the gel.
#pragma once
#include "render/drawer.h"
#include "render/face.h"
#include "render/font.h"
#include "render/palette.h"
#include "render/rig/layers.h"
#include "render/screens.h"
#include "render/stream.h"
#include "render/surface.h"

namespace render::gel {

struct Raster;
struct RowLayout;
// What of a text shows: its first `keep` columns, then "…" when it's `cut`,
// then its last `tail` columns when the cut is in its middle.
struct Fit {
  int keep = 0;
  bool cut = false;
  int tail = 0;
};
// How wide that much of `s` is in `f`, px.
int fitWidth(const Font& f, const char* s, Fit fit);
// A text in `room` px as render::cutAt cuts it.
Fit fitText(const Font& f, const char* s, int room);
// An agent's name in `room` px: whole when it fits, else cut at the
// end of a word when that keeps at least two thirds of the columns before
// the "…", else mid-word. A name that came already cut, ending "..", ends
// in the "…" instead.
Fit fitName(const Font& f, const char* s, int room);
// The same with the cut in its middle, "tw…ocs", so two names that start
// alike still differ: the end has half the room.
Fit fitMiddle(const Font& f, const char* s, int room);
// Where `s`'s last `cols` columns start.
const char* tailOf(const char* s, int cols);
// Text in the fonts' glyphs (render::nextGlyph), its cells' top left at
// (x, y): at most `room` px of it, cut as render::cutAt cuts it, ending in
// "…"; or as `fit` says. Returns the x after it.
int text(Raster& r, const Font& f, int x, int y, const char* s, uint16_t ink, int room = 1 << 20);
int text(Raster& r, const Font& f, int x, int y, const char* s, uint16_t ink, Fit fit);
// The same text, its cells' top left at (x16, y16), sixteenths of a pixel,
// so a word that moves glides rather than steps: on a whole pixel it's
// text()'s, and between them each pixel takes its four nearest cells'
// coverage, each by how near it is. It touches only the pixels it draws.
void text16(Raster& r, const Font& f, int x16, int y16, const char* s, uint16_t ink);
// The gel's largest font (fonts_gel.h, which only lane.cpp holds): the
// work stream's word forward.
const Font& bubbleFont();

// The lane, from the row's top down: the bubble while Boop speaks, else
// the caption (the reaction's reason, the narration, in the large font and
// a light grey), else the row at the strip's opacity, and at `rowAlpha`
// (0–255) while a low sign rises over it.
void paintLane(Surface& surface, const char* bubble, const Strip& strip, const char* caption = nullptr,
               int rowAlpha = 255);
// What a lane shows, as a key that's the same exactly when its pixels are
// (never 0), but for its parts, the row's small Boops, which have keys of
// their own (Surface::laneParts): what paintLane records as the
// surface's laneKey.
uint32_t laneKey(const char* bubble, const Strip& strip, const char* caption = nullptr, int rowAlpha = 255);
// The work's term, fitted to `room` px: too long, a file's name loses its
// extension first ("editing Core +12"), and only then is the phrase cut.
// `fitted` holds it when it changed.
const char* fitTerm(const char* term, const Font& f, int room, char (&fitted)[Stream::kDoingBytes]);
class Engine;
struct PastimeShow;
// A whole frame, as GelFace::draw draws it: the body, with the rig's
// channels on it, the face art, what it wears as the layer stack shows it
// at t, the props, the pastime playing (render/gel/pastimes.h), the work
// stream at `now`, the device's time (render/gel/stream.h: the word
// forward), the card it holds
// (render/gel/card.h; true when it drew it) or the one that has just left it,
// `going`, then the lane, unless this
// surface already shows it, with the low sign (render/gel/low_sign.h) or the
// card's steps in the row's place, then the title over the row and the top
// line, the work's term in it. While the agents' list shows
// (render/gel/drawer.h) it takes the lane's place, the body small above it, and
// the pastimes, the stream, the sign and the finished turn wait for it to shut.
bool paintFrame(Surface& surface, const Engine& e, bool mouthOpen, int dy, const char* bubble, const SignShow& sign,
                const Strip& strip, const DoneShow& done = {}, const rig::Channels& rig = rig::kRest,
                const rig::Layers* layers = nullptr, uint32_t t = 0, const Stream* stream = nullptr, uint32_t now = 0,
                const PastimeShow* pastimes = nullptr, const Drawer* drawer = nullptr, const char* caption = nullptr,
                const CardShow* card = nullptr, const CardShow* going = nullptr);
// Nothing in the lane or on the top line is cut (but for what needs you, which
// shows at once): what goes fades out over kGoesMs, and what's next, or
// comes back, fades in over kComesMs once it has.
constexpr int kGoesMs = 80, kComesMs = 120;
// Switching the agent the screen follows: a swipe under way in the bar
// (dragSwitch, px across) moves the top line and the card a third of the
// finger's way, at most kSwitchPx; let go, they wait kAnswerMs for the
// Mac's answer and spring back over kSwitchMs. The switch takes them on out
// the way they went, over kSwitchOutMs, and slides the next one's in from the
// side switched toward, all in kSwitchMs, while Boop stays. One that needs
// you comes in at once.
// noteSwitch reads each frame's strip; switchDx is how far off, in px, the
// watched agent's things are now.
constexpr uint32_t kSwitchMs = 320, kSwitchOutMs = 90, kAnswerMs = 250;
constexpr int kSwitchPx = 90;
void dragSwitch(int dx);
// What a finger is pressing (Face::press): the item in the row, "+N", the
// top line or the card's words go to kPressedDim of 255 while it's there.
constexpr int kPressedDim = 140;
void pressItem(int what);
int pressedItem();
void noteSwitch(const Strip& strip, uint32_t now);
int switchDx(uint32_t now);
// Whether it's still the one before that shows, on its way out.
bool switchLeaves(uint32_t now);
// The watched agent's lane slot this frame, with several agents, else -1:
// the desk's monitor is lit in its colour.
int watchedSlot();
// The words Boop itself holds up in the lane of the frame drawn last, a sign's
// or a celebration's, also on a bare strip, which draws none; null for none.
const char* laneWords();
// Whether the last frame drew the top line naming an agent (one a tap
// opens; not the work alone, with no agents sent), and the row of agents
// (not the bubble, the caption or a low sign in its place): what a finger
// can tap.
bool headShown();
// Today's line under an empty stage: "3 turns today · 45 XP", either alone
// when the other is 0; false, and nothing, when both are.
bool todayWords(const Strip& s, char* out, size_t n);
// The row's layout for this strip on this surface, kept from the last
// call while what it reads is the same.
const RowLayout& rowLayout(const Strip& s, const Surface& surface);
// For tests: how many times a kept picture (the top line, an opaque
// capsule's middle) was laid on again
// instead of drawn.
uint32_t lanePastes();
bool rowShown();

// The old line's row, where the bubble and the drawer's sheet hang from.
constexpr int kLineUp = 12;
inline int lineRow(int height) { return height * kStripTop / kHeight - height * kLineUp / 410; }

}  // namespace render::gel
