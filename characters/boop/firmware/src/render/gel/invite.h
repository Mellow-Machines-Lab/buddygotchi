// The gel's invite (render::InviteShow, the `do`'s `invite`): after a skit it
// comes up to the glass, holds a pose, and the place to touch glows, a word
// by it; a touch there pays off.
//
// - palm: a hop, and one palm flat on the glass beside its right eye, the
//   glow round it: a tap is a high five, a clap and a ring, a hop and a
//   wobble, sparks off the palm. Missed, it looks at its palm and lowers
//   it off the glass.
// - lean: it perks up and rests its cheek on the glass, the patch pale
//   where it touches, glowing: a stroke is a purr, a fast small wiggle,
//   eyes shut, little hearts rising. Missed, it eases off and shrugs.
// - back: it stomps and turns its back, and now and then looks over its
//   shoulder, one eye at the rim, its back glowing: a stroke there is a
//   sigh, its shoulders dropping as it comes round, calmer, a puff of
//   breath. Missed, it gets over it by itself and comes round. Asked for
//   two strokes (`times`), it shrugs the first off: the stomp and the turn
//   again.
// - nose: it bobs up and presses its nose to the glass, face on, the patch
//   pale between its eyes, glowing: a tap there is a giggle, quick bounces,
//   eyes squeezed, sparks off its nose. Missed, it peels off and blinks.
// - up: a hop, and both arms raised over its head, hands opening and
//   closing, the glow over it: lifted off the desk it wiggles in your
//   hand, hearts and sparks round it. Missed, its arms sink.
//
// Missed, the invite is held (kHeld) over whatever look comes next, small
// enough to work beside: the palm stays up at its side with a soft glow,
// a stroke's pass crosses its brow now and then, and a touch then is late.
//
// Every pose's and payoff's body and hands are the pack's rig clips
// (render/gel/moves.h), the back and the spin on the rig's `turn`; what's
// here is what no clip is: the glow, the word, the payoff's sparks, hearts
// or breath, the "+3 XP" low sign, the face it wears and the sound. Light
// means "this is for you": for a tap the glow breathes and a ripple goes out
// from it now and then, so it reads as "touch here" with no word; for a
// stroke it never stands still, but passes across the place as a finger
// would (the pass), so it reads as "stroke here". A late touch (kLate)
// brings it back, pleased, into the payoff. A function of the InviteShow,
// the body's anchors and its hands alone, so the board, the simulator and
// the Mac's mirror draw the same.
#pragma once
#include <cstdint>

#include "render/face.h"
#include "render/gel/hands.h"
#include "render/gel/low_sign.h"
#include "render/gel/painter.h"
#include "render/gel/raster.h"
#include "render/rig/rig.h"
#include "render/surface.h"

namespace render::gel {

// The glow's radius about the place to touch, px at the body's own size,
// and its breath and its ripple's period.
constexpr int kGlowRadius = 30, kGlowBreathMs = 1400, kRippleMs = 1600;

// A stroke's pass: its light comes up at the left of the place, glides
// right over kPassGlideMs, easing in and out yet never still, its trail a
// third of its way behind it, and fades, kPassMs a pass.
constexpr int kPassMs = 1100, kPassGlideMs = 900;
// An ask held (InviteShow::kHeld): the glow at this much of the pose's
// (Q12), and a ripple or a stroke's pass once in this long, so it stays in
// the corner of your eye and no more.
constexpr int kHeldGlow = 2600, kHeldPassMs = 5500;
struct InvitePass {
  int y = 0, from = 0, to = 0;  // the row it glides along, and where it starts and stops, px
  int head = 0, tail = 0;       // its light now, and its trail's far end, px along the row
  int reach = 0;                // how far its light reaches about its head, px
  int shown = 0;                // how much of it shows, Q12: none between passes
};
// Whether the pose asks for a stroke (the lean and the back), not a tap.
bool invitesStroke(const InviteShow& show);
// A stroke's pass at the invite's time, across the body (`at`) from a fifth
// of its width to four fifths: along its back's middle, or the lean's brow,
// above its eyes; inside the screen and above the strip. None for a tap's
// invite; its way, with none showing, once the pose is over.
InvitePass invitePass(const InviteShow& show, const Surface& s, const rig::Anchors& at, int radius);
// The body answers the pass a little: it leans with it and squashes under
// it as the light goes by.
void addInvitePass(rig::Channels& c, const InviteShow& show);

// The face it wears now, by expression name: the pose's, the payoff's or a
// late turn's; null for the mood's own (the shrug, the sigh's first
// breath). The back's is side-eye, whatever the mood.
const char* inviteFace(const InviteShow& show);
// The place to touch, where it glows: px on the surface, the palm (the
// right hand, `hands[1]`), the cheek or the nose on the glass (the anchors'
// patch), its back, or over its head between its raised hands; and the
// glow's radius there.
Point inviteSpot(const InviteShow& show, const rig::Anchors& at, const Hand hands[2], int& radius);
// The glow and its ripple, or a stroke's pass, behind a palm.
void paintInviteGlow(Surface& s, const InviteShow& show, const rig::Anchors& at, Point spot, int radius);
// Over it all: a ring round the palm, the label, and the payoff's sparks,
// hearts or breath.
void paintInvite(Surface& s, const InviteShow& show, const rig::Anchors& at, Point spot, int radius);
// While a payoff earns XP: a low sign saying it, "+3 XP" on its chip.
LowSign inviteSign(const InviteShow& show);
// How far into its payoff it is at its time now, -1 before it (a late
// one's turn first).
int payoffAge(const InviteShow& show);
// The payoff's one sound, from the face's effect bank (render/gel/sounds.h):
// its recipe, how loud (of 255) and how high (permille).
struct InviteSound {
  const char* recipe = nullptr;
  uint8_t gain = 0;
  uint16_t pitch = 1000;
};
InviteSound inviteSound(InvitePayoff payoff);

}  // namespace render::gel
