// The card an agent handed Boop (render/face.h's CardShow, the Mac's
// `state.card`), the live picture of its work and its show: one frame for all
// of them, and for the scenes (render/gel/show_scene.h). Whose it is on top,
// in its lane's colour, with an x at the end of its line; one title under it,
// in white, read from a chair; the picture, if it has one, on the black; and
// at the foot one grey line, with a short bar for each step over it. Boop is
// always whole in it: at its desk, a little smaller, under a card of words,
// and small on the floor beside a picture.
//
// THE SCREEN'S RULE for a card: it's part of Doing, as the work stream is.
// It's drawn only while nothing above Doing has the screen (needs you,
// listening, a Moment and its sign, an ask, a low sign, the drawer), which
// Behaviour::cardShow and paintFrame decide, and it comes back after. While
// one is up no pastime is dealt and it doesn't type along (GelFace). With
// several agents the row keeps the foot, and the grey line goes beside the
// name. A swipe across it asks the Mac for the next, a tap opens it, and a tap
// on its x or a swipe down puts it away (app/device.cpp).
#pragma once
#include "render/face.h"
#include "render/gel/painter.h"
#include "render/gel/raster.h"
#include "render/gel/show_scene.h"
#include "render/rig/rig.h"
#include "render/surface.h"

namespace render::gel {

struct CardLayout {
  // It fades up over this long.
  static constexpr uint32_t kRiseMs = 220;
  // The middles of the name's line and the title's, the picture's top, the
  // floor, and the foot's bars and words, of 410 rows.
  static constexpr int kNameY = 27, kTitleY = 62, kPictureTop = 78, kFloorY = 311, kBarsY = 352, kFootY = 382;
};

// Whether it has a picture, drawn or live, that Boop stands beside.
inline bool cardPictured(const CardShow& c) { return c.pic && c.pic != 'p'; }
// Whether two are the same card, whatever its words say by now.
bool sameCard(const CardShow& a, const CardShow& b);
// A card as it was last drawn, its words its own, to go by when it leaves
// (kCardGoesMs): the Mac's next state has already written over them.
constexpr uint32_t kCardGoesMs = 160;
struct CardKept {
  CardShow card;
  void keep(const CardShow& c);

 private:
  char text[CardShow::kTextBytes], small[CardShow::kSmallBytes], agent[CardShow::kAgentBytes];
  char headline[CardShow::kHeadlineBytes], step[CardShow::kTextBytes], next[CardShow::kTextBytes];
  char file[CardShow::kRows][CardShow::kFileBytes];
};
// Where Boop stands with it up (a scene says its own).
ScenePose cardPose(const Surface& surface, const CardShow& card);
// Where a finger is on it: its head, or with a picture all of the screen over
// the lane.
Box cardBox(const Surface& surface, const CardShow& card);
// Its x, which puts it away: the middle of the mark, at the end of the line
// with whose it is; and whether
// (x, y) on the surface is on it, a finger's width round.
struct CardClose {
  static constexpr int kArm = 6, kReach = 64;
  int x = 0, y = 0;
};
CardClose cardClose(const Surface& surface);
bool cardCloseAt(const Surface& surface, int x, int y);
// The head every card and scene has: whose it is, in `lane`, with `beside`
// in grey after it (null for none), the x, and the title; the title alone
// with no `agent`.
void paintCardHead(Raster& r, const char* agent, const char* beside, const char* title, uint16_t lane, int dx = 0);
// The card but for its foot; `row`, the agents' row has the lane.
void paintCard(Surface& surface, const CardShow& card, bool row, int dx = 0);
// The floor Boop and a picture share, behind Boop.
void paintCardFloor(Surface& surface, const CardShow& card);
// The foot: a bar a step and the grey line, in the lane's rows, for a card
// with steps; and all it draws from, so a lane that shows it is kept.
bool cardHasFoot(const CardShow& card);
void paintCardFoot(Surface& surface, const CardShow& card);
uint32_t cardFootKey(const CardShow& card);

}  // namespace render::gel
