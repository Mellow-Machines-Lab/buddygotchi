#include "render/gel/show_scene.h"

#include <algorithm>
#include <cstring>

#include "render/face.h"
#include "render/font.h"
#include "render/gel/card.h"
#include "render/gel/fixed.h"
#include "render/gel/frame.h"
#include "render/gel/lane.h"
#include "render/gel/motion.h"
#include "render/gel/raster.h"
#include "render/gel/subpixel.h"
#include "render/palette.h"

namespace render::gel {
namespace {

constexpr int kTracks = int(SceneTrack::kCount), kMostPoints = 64;

// The script, read in order: past its end, zeros.
struct Reader {
  const uint8_t* at;
  const uint8_t* end;
  bool more() const { return at < end; }
  int u8() { return at < end ? *at++ : 0; }
  int u16() {
    const int lo = u8();
    return lo | u8() << 8;
  }
  int i16() { return int16_t(u16()); }
  // The next `n` bytes, or what's left of them.
  Reader take(int n) {
    const uint8_t* from = at;
    at += std::min<ptrdiff_t>(n, end - at);
    return {from, at};
  }
};

struct Header {
  bool ok = false;
  uint32_t length = 0, rest = 0;
  int items = 0;
};
Header header(Reader& r) {
  Header h;
  if (r.u8() != 'S' || r.u8() != '1') return h;
  h.length = uint32_t(r.u16()), h.rest = uint32_t(r.u16()), h.items = r.u8();
  h.ok = h.length > 0;
  return h;
}

// How far along `u` (Q12) is, by the key's ease (the Mac's ShowScene.Ease):
// smooth, steady, held till the key, past it and back, falling, slowing.
int eased(int u, int ease) {
  const int left = 4096 - u;
  switch (ease) {
    case 1: return u;
    case 2: return u >= 4096 ? 4096 : 0;
    case 3: {
      const int64_t sq = int64_t(left) * left / 4096;
      return int(4096 + (sq * 6963 - sq * left / 4096 * 11059) / 4096);
    }
    case 4: return u * u / 4096;
    case 5: return 4096 - left * left / 4096;
    default: return int(int64_t(u) * u / 4096 * (3 * 4096 - 2 * u) / 4096);
  }
}

struct Item {
  int kind = 0, a = 0, b = 0;
  uint16_t ink = 0;
  Reader data{nullptr, nullptr};
  int v[kTracks];
  int operator[](SceneTrack t) const { return v[int(t)]; }
};

// The next item, its tracks at `ms`.
Item next(Reader& r, uint32_t ms) {
  Item it;
  for (int& v : it.v) v = 0;
  it.v[int(SceneTrack::kScale)] = it.v[int(SceneTrack::kAlpha)] = 1000;
  it.v[int(SceneTrack::kFace)] = -1;
  it.kind = r.u8(), it.ink = uint16_t(r.u16()), it.a = r.u8(), it.b = r.u8();
  it.data = r.take(r.u8());
  const int tracks = r.u8(), now = int(ms);
  for (int i = 0; i < tracks && r.more(); ++i) {
    const int what = r.u8(), keys = r.u8();
    int at = 0, value = 0, out = 0;
    bool found = false;
    for (int k = 0; k < keys; ++k) {
      const int t = r.u16() * 10, v = r.i16(), ease = r.u8();
      if (!k && now <= t) out = v, found = true;
      if (!found && now < t)
        out = value + int(int64_t(v - value) * eased((now - at) * 4096 / std::max(1, t - at), ease) / 4096),
        found = true;
      at = t, value = v;
    }
    if (what < kTracks) it.v[what] = found ? out : value;
  }
  return it;
}

// Where the play is at `ms`: into it, and which time round.
uint32_t playMs(const Header& h, uint32_t ms) { return std::min(ms % (h.length + h.rest), h.length); }

ScenePose poseAt(const Surface& s, Reader r, int items, uint32_t ms) {
  ScenePose p;
  for (int i = 0; i < items && r.more(); ++i) {
    const Item it = next(r, ms);
    if (it.kind != int(SceneItem::kBoop)) continue;
    p.on = true;
    p.move.dx16 = it[SceneTrack::kX] * s.width / 502 - s.width * 8;
    p.move.dy16 = it[SceneTrack::kY] * s.height / 410 - floorY(s) * 16;
    p.move.scale = it[SceneTrack::kScale] * 4096 / 1000;
    p.move.squash = -it[SceneTrack::kSquash] * 4096 / 1000;
    p.move.lean = it[SceneTrack::kLean] * 4096 / 1000;
    p.gazeX = it[SceneTrack::kGazeX], p.gazeY = it[SceneTrack::kGazeY];
    int face = it[SceneTrack::kFace];
    Reader names = it.data;
    // A name is whole only with its 0.
    if (face >= 0 && names.at < names.end && !names.end[-1]) {
      for (; face > 0 && names.more(); --face) names.at += std::strlen(reinterpret_cast<const char*>(names.at)) + 1;
      if (names.more()) p.face = reinterpret_cast<const char*>(names.at);
    }
    break;
  }
  return p;
}

// An item's points on the surface: round its place, at its size and turn.
struct Placed {
  const Surface& s;
  int x, y, scale, c, sn;
  Placed(const Surface& surface, const Item& it)
      : s(surface), x(it[SceneTrack::kX]), y(it[SceneTrack::kY]), scale(it[SceneTrack::kScale]) {
    const int turn = it[SceneTrack::kTurn] * 4096 / 3600;
    c = sinTurn(turn + 1024), sn = sinTurn(turn);
  }
  Point operator()(int px, int py) const {
    const int64_t qx = int64_t(px) * scale / 1000, qy = int64_t(py) * scale / 1000;
    return {int((x + (qx * c - qy * sn) / 4096) * s.width / 502),
            int((y + (qx * sn + qy * c) / 4096) * s.height / 410)};
  }
  int size(int v) const { return int(int64_t(v) * scale / 1000 * s.height / 410); }
};

void shape(Raster& r, const Point* v, int n, int line16, bool closed, uint16_t ink) {
  if (line16)
    r.stroke16(v, closed ? n + 1 : n, line16, ink);
  else
    r.polygon16(v, n, ink);
}

void paintItem(Raster& r, const Item& it, uint16_t lane) {
  r.alpha = std::clamp(it[SceneTrack::kAlpha], 0, 1000) * 255 / 1000;
  if (r.alpha <= 2 || it[SceneTrack::kScale] <= 0) return;
  const uint16_t ink = it.ink == kSceneLane ? lane : it.ink;
  const Placed at(r.s, it);
  Reader d = it.data;
  Point v[kMostPoints + 1];
  switch (SceneItem(it.kind)) {
    case SceneItem::kBox: {
      const int ox = d.i16(), oy = d.i16(), w = it[SceneTrack::kW], h = it[SceneTrack::kH];
      if (w <= 0 || h <= 0) return;
      const int x0 = ox - w / 2, y0 = it.b & kFoot ? oy - h : oy - h / 2;
      const int radius = std::min({it.a * 16, w / 2, h / 2});
      int n = 0;
      if (radius <= 0) {
        v[n++] = at(x0, y0), v[n++] = at(x0 + w, y0), v[n++] = at(x0 + w, y0 + h), v[n++] = at(x0, y0 + h);
      } else {
        // Five points a corner, from the top left's left round.
        for (int k = 0; k < 4; ++k) {
          const int cx = k == 0 || k == 3 ? x0 + radius : x0 + w - radius, cy = k < 2 ? y0 + radius : y0 + h - radius;
          for (int j = 0; j <= 4; ++j) {
            const int turn = 2048 + k * 1024 + j * 256;
            v[n++] = at(cx + radius * sinTurn(turn + 1024) / 4096, cy + radius * sinTurn(turn) / 4096);
          }
        }
      }
      v[n] = v[0];
      shape(r, v, n, at.size((it.b & ~kFoot) * 16), true, ink);
      break;
    }
    case SceneItem::kPath: {
      int n = 0;
      while (d.more() && n < kMostPoints) {
        const int px = d.i16(), py = d.i16();
        v[n++] = at(px, py);
      }
      if (!n) return;
      v[n] = v[0];
      shape(r, v, n, at.size(it.a * 16), it.b & 1, ink);
      break;
    }
    case SceneItem::kDisk: {
      const int ox = d.i16(), oy = d.i16(), radius = at.size(d.i16());
      const Point c = at(ox, oy);
      if (it.b)
        circle16(r, c.x, c.y, radius, at.size(it.b * 16), ink);
      else
        r.disk16(c.x, c.y, radius, ink);
      break;
    }
    case SceneItem::kWords: {
      const Point p = at(d.i16(), d.i16());
      char words[64];
      const size_t n = std::min<size_t>(size_t(d.end - d.at), sizeof words - 1);
      std::memcpy(words, d.at, n), words[n] = 0;
      const Font& f = it.a ? kSign : kLarge;
      const int w16 = stringWidth(f, words) * 16;
      text16(r, f, p.x - (it.b == 0 ? w16 / 2 : it.b == 2 ? w16 : 0), p.y - f.h * 8, words, ink);
      break;
    }
    case SceneItem::kRope: {
      // A curve from where it's tied to its loose end, hanging by its sag.
      const int tx = d.i16(), ty = d.i16(), sag = d.i16(), ex = at.x, ey = at.y;
      const int mx = (tx + ex) / 2, my = std::max(ty, ey) + sag;
      constexpr int kSteps = 16;
      for (int i = 0; i <= kSteps; ++i) {
        const int u = i, w = kSteps - i, all = kSteps * kSteps;
        v[i] = {(w * w * tx + 2 * u * w * mx + u * u * ex) / all * r.s.width / 502,
                (w * w * ty + 2 * u * w * my + u * u * ey) / all * r.s.height / 410};
      }
      r.stroke16(v, kSteps + 1, it.a * 16 * r.s.height / 410, ink);
      break;
    }
    default: break;
  }
}

int part(uint32_t ms) { return eased(int(std::min(ms, kSceneEaseMs)) * 4096 / int(kSceneEaseMs), 0); }

}  // namespace

ScenePose mixPose(const ScenePose& from, const ScenePose& to, int u) {
  const auto mix = [u](int a, int b) { return a + int(int64_t(b - a) * u / 4096); };
  ScenePose p = to;
  p.move.dx16 = mix(from.move.dx16, to.move.dx16), p.move.dy16 = mix(from.move.dy16, to.move.dy16);
  p.move.scale = mix(from.move.scale, to.move.scale), p.move.squash = mix(from.move.squash, to.move.squash);
  p.move.lean = mix(from.move.lean, to.move.lean);
  p.gazeX = mix(from.gazeX, to.gazeX), p.gazeY = mix(from.gazeY, to.gazeY);
  return p;
}

ScenePose scenePose(const Surface& s, const uint8_t* script, size_t bytes, uint32_t ms) {
  Reader r{script, script + bytes};
  const Header h = header(r);
  if (!h.ok) return {};
  const uint32_t into = ms % (h.length + h.rest);
  const ScenePose now = poseAt(s, r, h.items, playMs(h, ms));
  if (into >= kSceneEaseMs || !now.on) return now;
  const ScenePose before = ms >= h.length + h.rest ? poseAt(s, r, h.items, h.length) : ScenePose{};
  return mixPose(before, now, part(into));
}

void paintScene(Surface& s, const CardShow& c, uint16_t lane, bool behind) {
  if (!s.pixels || !c.scene) return;
  Reader r{c.scene, c.scene + c.sceneBytes};
  const Header h = header(r);
  if (!h.ok) return;
  Raster raster{s};
  // The props come up as it starts and go before it plays again; whose it
  // is and the headline stay.
  const uint32_t whole = h.length + h.rest, into = c.sceneMs % whole, ms = playMs(h, c.sceneMs);
  raster.fade = std::min(part(into), part(whole - into)) * 255 / 4096;
  bool passed = false;
  for (int i = 0; i < h.items && r.more(); ++i) {
    const Item it = next(r, ms);
    if (it.kind == int(SceneItem::kBoop))
      passed = true;
    else if (passed != behind)
      paintItem(raster, it, lane);
    if (passed && behind) break;
  }
  if (behind) return;
  raster.alpha = 255;
  raster.fade = c.sceneMs < whole ? part(c.sceneMs) * 255 / 4096 : 255;
  // Its x, at the end of the line with whose it is, which keeps clear of it.
  const CardClose x = cardClose(s, c);
  const auto line = [&](const Font& f, const char* words, int y, uint16_t ink, int side = 0) {
    const int room = s.width - 2 * std::max(s.inset(y, y + f.h) + 6, side), w = std::min(stringWidth(f, words), room);
    text(raster, f, (s.width - w) / 2, y, words, ink, room);
  };
  line(kLarge, c.agent, s.height * 8 / 410, lane, s.width - x.x + 3 * CardClose::kArm);
  constexpr int kArm = CardClose::kArm;
  constexpr uint16_t kCloseInk = rgb565(143, 166, 184);
  raster.line({x.x - kArm, x.y - kArm}, {x.x + kArm, x.y + kArm}, 3, kCloseInk);
  raster.line({x.x - kArm, x.y + kArm}, {x.x + kArm, x.y - kArm}, 3, kCloseInk);
  line(kSign, c.headline, s.height * 36 / 410, rgb565(232, 242, 250));
}

}  // namespace render::gel
