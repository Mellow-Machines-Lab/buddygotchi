#include "render/gel/row.h"

#include <algorithm>
#include <cstdio>
#include <cstring>

#include "render/gel/lane.h"
#include "render/palette.h"
#include "render/stream.h"

namespace render::gel {

namespace {

// The least x a box of rows [y0, y1) with corners of `radius` may start at on
// a panel w × h with corners of `corner`, clear of them.
int leftLimit(int w, int h, int corner, int y0, int y1, int radius = 0) {
  return Surface::insetOf(w, h, corner, y0, y1, radius) + kEdgeGap;
}

}  // namespace

// The rows the font's printable glyphs ever ink, top and bottom: the title
// draws in no others, so the rows above are free for a typing paw.
void inkRows(const Font& f, int& top, int& bottom) {
  top = f.h, bottom = 0;
  GlyphRow scratch;
  for (int g = 1; g < f.count; ++g)
    for (int y = 0; y < f.h; ++y) {
      const uint8_t* row = glyphRow(f, g, y, scratch);
      for (int b = 0; b < (f.w + 1) / 2; ++b)
        if (row[b]) top = std::min(top, y), bottom = std::max(bottom, y + 1);
    }
}

const char* askWords(char kind) {
  switch (kind) {
    case 'n': return "needs your OK";
    case 'q': return "has a question";
    case 'p': return "has a plan";
    default: return nullptr;
  }
}

MiniPose miniPose(char kind) {
  if (pipWorks(kind)) return MiniPose::kWorking;
  if (pipAsks(kind)) return MiniPose::kAsking;
  if (kind == 'd' || kind == 'a') return MiniPose::kDone;
  return kind == 'f' ? MiniPose::kFailed : MiniPose::kIdle;
}

int miniAlpha(char kind) {
  if (pipAsks(kind)) return 255;
  return kind == 'i' ? 140 : 217;
}

RowLayout::RowLayout(const Strip& s, int width, int height, int cornerRadius)
    : w(width), h(height), corner(cornerRadius) {
  const Surface panel{w, h, nullptr, corner};
  miniSize(panel, miniW, miniH);
  // The others, needs-you first, each kind in the pips' order.
  int order[Strip::kPips], n = 0;
  const int pips = std::min(s.pipCount, int(Strip::kPips));
  for (bool asks : {true, false})
    for (int i = 0; i < pips; ++i)
      if (i != s.watch && pipAsks(s.pipKind[i]) == asks) order[n++] = i;
  const bool watched = s.watch >= 0 && s.watch < pips;
  const int others = std::max(s.total, pips) - (watched ? 1 : 0);
  for (int m = n; m >= 0; --m)
    if (place(s, order, m, others - m)) {
      // "+N" says so when one it stands for needs you.
      for (int k = m; k < n; ++k) moreAsks |= pipAsks(s.pipKind[order[k]]);
      return;
    }
  count = 0, more = 0;
}

bool RowLayout::place(const Strip& s, const int* order, int n, int left) {
  const Font& f = nameFont();
  const int top = rowTop(), mid = middle(), gap = kRowGap;
  // Each part laid out from x 0, then the whole moved to where it's clear of
  // the panel's corners, centred when it can be: the least and most the
  // move may be.
  int x = 0, least = -(1 << 20), most = 1 << 20;
  auto clear = [&](Box b, int radius) {
    const int limit = leftLimit(w, h, corner, b.y0, b.y1, radius);
    least = std::max(least, limit - b.x0), most = std::min(most, w - limit - b.x1);
  };
  count = 0;
  for (int k = 0; k < n; ++k) {
    Item& it = items[count++];
    it = Item{};
    it.pip = order[k];
    it.asks = pipAsks(s.pipKind[it.pip]);
    const char* name = s.pipName[it.pip] ? s.pipName[it.pip] : "";
    if (it.asks) {
      const char* ask = askWords(s.pipKind[it.pip]);
      const int askCols = glyphCount(ask);
      it.name = fitName(name, std::max(askCols, kNameCols));
      const int textW = std::max(askCols, it.name.cols()) * f.w, tall = u(kAskH);
      const int width = kAskPad + miniW + kAskTextGap + textW + kAskEnd;
      it.box = {x, mid - tall / 2, x + width, mid - tall / 2 + tall};
      it.miniX = x + kAskPad, it.miniY = mid - miniH / 2;
      it.nameX = it.miniX + miniW + kAskTextGap, it.nameY = mid - f.h + u(1);
      it.askY = mid + u(1);
      clear(it.box, tall / 2);
      x += width;
    } else {
      it.name = fitName(name, kNameCols);
      const int nameW = it.name.cols() * f.w;
      const int width = std::max({kItemLeast, miniW, nameW});
      it.miniX = x + (width - miniW) / 2, it.miniY = top;
      it.nameX = x + (width - nameW) / 2, it.nameY = top + miniH - u(1);
      it.box = {x, top, x + width, it.nameY + f.h};
      clear({it.miniX, top, it.miniX + miniW, top + miniH}, 0);
      clear({it.nameX, it.nameY, it.nameX + nameW, it.nameY + f.h}, 0);
      x += width;
    }
    x += gap;
  }
  more = left > 0 ? left : 0;
  if (more) {
    const int d = u(kMoreDisk);
    moreBox = {x, mid - d / 2, x + d, mid - d / 2 + d};
    clear(moreBox, d / 2);
    x += d;
  } else if (count) {
    x -= gap;
  }
  if (least > most) return false;
  const int dx = std::clamp((w - x) / 2, least, most);
  auto move = [&](Box& b) { b.x0 += dx, b.x1 += dx; };
  for (int i = 0; i < count; ++i) {
    Item& it = items[i];
    move(it.box);
    it.miniX += dx, it.nameX += dx;
  }
  if (more) move(moreBox);
  // A finger's box: down to the panel's foot and up to the bar's top, and
  // across to half way to its neighbours, the ends to the panel's sides.
  const int hitTop = titleTop();
  const int parts = count + (more ? 1 : 0);
  auto boxOf = [&](int i) -> Box& { return i < count ? items[i].box : moreBox; };
  auto hitOf = [&](int i) -> Box& { return i < count ? items[i].hit : moreHit; };
  for (int i = 0; i < parts; ++i) {
    const Box& b = boxOf(i);
    const int x0 = i == 0 ? 0 : (boxOf(i - 1).x1 + b.x0) / 2;
    const int x1 = i == parts - 1 ? w : (b.x1 + boxOf(i + 1).x0) / 2;
    hitOf(i) = {x0, hitTop, x1, h};
  }
  return true;
}

int RowLayout::at(int x, int y) const {
  auto in = [&](const Box& b) { return x >= b.x0 && x < b.x1 && y >= b.y0 && y < b.y1; };
  for (int i = 0; i < count; ++i)
    if (in(items[i].hit)) return items[i].pip;
  if (more && in(moreHit)) return kMore;
  return -1;
}

void titleWords(const Strip& s, char* out, int size) {
  const int all = std::max(s.total, s.pipCount), working = std::min(s.busy, all);
  if (all < 2)
    out[0] = '\0';
  else if (working > 0)
    std::snprintf(out, size_t(size), "%d %s working", working, working == 1 ? "Boop" : "Boops");
  else
    std::snprintf(out, size_t(size), "%d Boops resting", all);
}

HeadLine headLine(const Strip& s, const HeadFacts& facts, int w, int h, int corner, int dx) {
  HeadLine l;
  const int pips = std::min(s.pipCount, int(Strip::kPips));
  const bool watched = s.watch >= 0 && s.watch < pips;
  // With no agents sent (an older Mac, or a state with work alone), the
  // work alone while something works: its lane's dot and its term.
  const bool workAlone = !watched && !s.agent && pips < 1;
  if (s.noApp || (workAlone && s.busy <= 0 && !(facts.term && *facts.term))) return l;
  l.shows = true;
  l.opens = watched;
  const Font& f = kLarge;
  const char kind = watched ? s.pipKind[s.watch] : 0;
  // The name: the front one's; a request from an older Mac with no pips
  // names its thread, else its project, else its agent.
  if (watched || pips > 0)
    l.name = s.who ? s.who : "";
  else if (s.agent)
    l.name = s.name && *s.name ? s.name : s.project && *s.project ? s.project : s.agent;
  const uint16_t grey = rgb565(kNarrationRgb);
  l.dot = laneInkOr(watched ? s.pipSlot[s.watch] : workAlone ? facts.termSlot : -1, rgb565(kGrabberRgb));
  // Its phrase, the first that applies: needs you, a finish, work, rest.
  l.asks = s.agent || pipAsks(kind);
  const char* phrase = "resting";
  bool work = false;
  l.phraseInk = grey;
  if (l.asks) {
    const char* words = facts.unknownAsk ? "needs you" : askWords(s.agent ? s.attnKind : kind);
    phrase = words ? words : "needs you";
    l.phraseInk = rgb565(kAmberRgb);
    l.dot = s.agent && !watched ? rgb565(kAmberRgb) : l.dot;
  } else if (facts.finish || kind == 'd' || kind == 'f' || kind == 'a') {
    const Outcome o = facts.finish  ? facts.outcome
                      : kind == 'd' ? Outcome::kSuccess
                      : kind == 'f' ? Outcome::kFailure
                                    : Outcome::kNone;
    if (o == Outcome::kSuccess)
      phrase = "done", l.phraseInk = rgb565(kSageRgb);
    else if (o == Outcome::kFailure)
      phrase = "failed", l.phraseInk = rgb565(kClayRgb);
    else
      phrase = "replied";
  } else if (pipWorks(kind) || (!watched && (s.busy > 0 || workAlone))) {
    work = true;
    if (facts.term && *facts.term)
      phrase = facts.term, l.phraseInk = facts.termInk ? facts.termInk : grey;
    else
      phrase = "working";
  }
  // The room: inside the panel's corners on the text's rows, and the
  // capsule's, less the dot and the gaps.
  constexpr int kDot = 11, kDotGap = 10, kPad = 18;
  l.textY = h * kHeadMiddle / 410 - f.h / 2;
  const int capTop = h * kHeadCapsuleTop / 410, capH = h * kHeadCapsuleH / 410;
  // The text's own rows, those its glyphs ink, against the corners.
  static int inkTop = -1, inkBottom = 0;
  if (inkTop < 0) inkRows(f, inkTop, inkBottom);
  const int textLeft = leftLimit(w, h, corner, l.textY + inkTop, l.textY + inkBottom);
  const int left =
      l.asks ? std::max(textLeft, leftLimit(w, h, corner, capTop, capTop + capH, capH / 2) + kPad) : textLeft;
  const bool named = l.name && *l.name;
  const int room = w - 2 * left - kDot - kDotGap - (named ? f.w : 0), cols = room / f.w;
  const int n = named ? glyphCount(l.name) : 0;
  // A state's words are whole, and the name has the rest. A work's term
  // leaves the name kNameKeeps columns, or all it needs, and has the rest;
  // too long, a file's name loses its extension before it's cut (fitTerm),
  // and the to-do list follows it while there's room.
  if (work && phrase == facts.term) {
    const int p = glyphCount(phrase);
    int nameCols = n + p <= cols ? n : std::min(n, std::max(kNameKeeps, cols - p));
    // A name cut at a word leaves its last columns to the term.
    if (named) l.nameFit = fitName(l.name, nameCols), nameCols = l.nameFit.cols();
    const int phraseCols = cols - nameCols;
    char fitted[Stream::kDoingBytes];
    std::snprintf(l.phrase, sizeof l.phrase, "%s", fitTerm(facts.term, f, phraseCols * f.w, fitted));
    l.phraseFit = fitText(l.phrase, phraseCols);
  } else {
    std::snprintf(l.phrase, sizeof l.phrase, "%s", phrase);
    l.phraseFit = {glyphCount(l.phrase), false};
    if (named) l.nameFit = fitName(l.name, cols - l.phraseFit.keep);
  }
  if (work && s.todoTotal > 0 && !l.phraseFit.cut) {
    char todo[24];
    std::snprintf(todo, sizeof todo, " \xC2\xB7 %d/%d", s.todoDone, s.todoTotal);
    if (l.nameFit.cols() + l.phraseFit.keep + glyphCount(todo) <= cols &&
        std::strlen(l.phrase) + std::strlen(todo) < sizeof l.phrase)
      std::strcat(l.phrase, todo), l.phraseFit = {glyphCount(l.phrase), false};
  }
  const int nameW = l.nameFit.cols() * f.w, phraseW = l.phraseFit.cols() * f.w;
  l.width = kDot + kDotGap + nameW + (nameW && phraseW ? f.w : 0) + phraseW;
  const int x0 = (w - l.width) / 2 + dx;
  l.dotX = x0 + kDot / 2, l.nameX = x0 + kDot + kDotGap, l.phraseX = l.nameX + nameW + (nameW ? f.w : 0);
  l.capsule = {x0 - kPad, capTop, x0 + l.width + kPad, capTop + capH};
  return l;
}

}  // namespace render::gel
