// What a touch on the screen was, from its path: a tap, a swipe (one that
// travels and lets go quickly), a stroke (a slower one, or a rub back and
// forth; one the wrong way, upward, ruffles), a tickle (a finger wiggling
// in one spot), a boop on the nose (a tap on the face's middle), or a hold
// (a finger kept still), or a lean (the same, on a face that takes it). Pure
// C++, fed the touch's canvas positions as they come; the canvas is
// 320 × 240 on both boards (the AMOLED's panel is mapped onto it).
#pragma once
#include <cstdint>
#include <cstdlib>

#include "render/types.h"

namespace app {

class TouchGesture {
 public:
  // A stroke or a swipe travels this far from where it began; a stroke
  // that goes up more than sideways is a ruffle.
  static constexpr int kStrokePx = 40;
  // A touch that travels a stroke's way and lets go faster than this (its
  // velocity, which the face carries on) is a swipe by its path; a slower
  // one is the deliberate stroke. Where it began decides past that
  // (app::Device): on the body a stroke however fast, off it a swipe
  // however slow; only an invite's touch off the body goes by its path.
  static constexpr int kSwipePxPerS = 600;
  // A tickle wiggles this far in all, inside a spot this wide; a wiggle
  // as long that strays wider is a rub, a stroke, even one that ends
  // where it began. Its way counts only steps of more than kJitterPx, so a
  // finger held still on a panel that jitters goes nowhere.
  static constexpr int kTicklePathPx = 90, kTickleSpotPx = 36;
  static constexpr int kJitterPx = 2;
  // The face's nose, where a tap is a boop: a small spot under the eyes,
  // so a poke anywhere else stays a poke.
  static constexpr int kNoseX = 160, kNoseY = 134, kNoseHalf = 14;
  // A hold is a finger kept down kHoldMs inside a spot kHoldSpotPx wide
  // each way, the width of a stroke's travel: a finger held a second
  // drifts, and a hold that drifts is still a hold.
  static constexpr uint32_t kHoldMs = 1000;
  static constexpr int kHoldSpotPx = 40;
  // A lean is a finger at rest: kLeanMs without leaving a spot kLeanSpotPx
  // each way of where it stopped, nor wiggling kLeanWigglePx inside it, which
  // is on its way to a tickle. Past kDozeMs at rest, Boop dozes on it. The
  // spot is narrower than a hold's, so a slow stroke never leans.
  static constexpr uint32_t kLeanMs = 1000, kDozeMs = 5000;
  static constexpr int kLeanSpotPx = 16, kLeanWigglePx = 45;
  // The finger's velocity as it lets go is over its last readings this
  // long (at least the last two).
  static constexpr uint32_t kFlingMs = 80;
  // A firm finger bounces: the AMOLED's chip reports it lifted, and then a
  // new touch, while it's still down. On the owner's board one press gave 2
  // to 4 taps 150 to 400 ms apart, release to release. A touch that goes
  // down within kBounceMs of the last one's lift, and within kBouncePx of
  // where that one was last (a hold's spot, as a finger drifts), is the same
  // press (bounce): the first said what it was. Two taps half a second
  // apart are two. One press never bounced more than kBounces times, so what
  // still comes after those is a finger jabbing, and each counts, until it
  // rests for kJabRestMs.
  static constexpr uint32_t kBounceMs = 300, kJabRestMs = 600;
  static constexpr int kBouncePx = 40, kBounces = 3;

  // What a touch was, on release.
  enum Kind : uint8_t { kTap, kSwipe, kGesture, kLean };

  // Where it went down and where it was last, and how long that took.
  struct Path {
    int x0 = 0, y0 = 0, x = 0, y = 0;
    uint32_t ms = 0;
  };

  void down(int x, int y, uint32_t t);
  void move(int x, int y, uint32_t t);
  // Whether the touch, still down at t, is a hold: kHoldMs since it went
  // down and never outside its spot.
  bool held(uint32_t t) const;
  // How long the finger, still down at t, has been at rest.
  uint32_t restMs(uint32_t t) const { return t - restAt_; }
  // What it was, on release: a gesture names the board's own reaction to it
  // in g, and a swipe the stroke (or the ruffle) it would be, slower.
  // One the face leaned into (`leant`) is a lean, however its finger shook,
  // unless it travelled a stroke's way: that stays the stroke it was.
  Kind up(render::Gesture& g, bool leant = false) const;
  // How fast the finger moved over its last kFlingMs, in px a second; none
  // for a finger that was still.
  void velocity(int& vx, int& vy) const;
  // Whether it is a stroke's way (kStrokePx) from where it went down.
  bool travelled() const;
  Path path() const;
  // How far it has strayed from where it went down, the wider of its
  // box's width and height.
  int spread() const;
  // Whether a touch down at (x, y), `gapMs` after the one that went `last`
  // let go, is that one's press bounced, which has bounced `bounced` times.
  static bool bounce(const Path& last, uint32_t gapMs, int x, int y, int bounced) {
    return bounced < kBounces && gapMs < kBounceMs && std::abs(x - last.x) <= kBouncePx && std::abs(y - last.y) <= kBouncePx;
  }

 private:
  static constexpr int kSamples = 8;  // the latest readings, for the velocity
  struct Sample {
    int x, y;
    uint32_t t;
  };
  int x0_ = 0, y0_ = 0, minX_ = 0, maxX_ = 0, minY_ = 0, maxY_ = 0;
  int path_ = 0;
  int wayX_ = 0, wayY_ = 0;  // where path_ last counted a step from
  uint32_t t0_ = 0;
  int restX_ = 0, restY_ = 0, restPath_ = 0;  // where it came to rest, and path_ then
  uint32_t restAt_ = 0;
  Sample samples_[kSamples] = {};
  int count_ = 0;  // readings so far; the newest is at (count_ - 1) % kSamples
  const Sample& last() const { return samples_[(count_ + kSamples - 1) % kSamples]; }
  void sample(int x, int y, uint32_t t);
};

}  // namespace app
