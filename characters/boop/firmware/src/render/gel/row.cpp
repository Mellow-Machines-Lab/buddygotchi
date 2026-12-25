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

// The mark of a cut, "…".
constexpr const char* kDots = "\xE2\x80\xA6";
constexpr size_t kDotsBytes = 3;

// `text`'s length without the mark of a cut at its end, and whether it had one.
size_t uncut(const char* text, bool& cut) {
  size_t n = std::strlen(text);
  cut = false;
  if (n >= 3 && !std::strcmp(text + n - 3, "\xE2\x80\xA6"))
    n -= 3, cut = true;
  else if (n >= 2 && !std::strcmp(text + n - 2, ".."))
    n -= 2, cut = true;
  return n;
}

// The bytes of `name` before the "…" in its middle, where the Mac cut it so
// that two names read apart; all of it for one with no such cut.
size_t beforeCut(const char* name) {
  const char* mid = std::strstr(name, kDots);
  return mid && mid[kDotsBytes] ? size_t(mid - name) : std::strlen(name);
}

// `name` cut in its middle to `room` px, `from` the end it keeps: letters go
// before the "…", and from the end's own start only when it is too wide alone.
Fit keepEnd(const Font& f, const char* name, const char* from, size_t head, int room) {
  room -= stringWidth(f, kDots);
  int tail = glyphCount(from);
  while (tail > 0 && stringWidth(f, tailOf(from, tail)) > room) --tail;
  char start[64];
  std::snprintf(start, sizeof start, "%.*s", int(head), name);
  return {cutAt(start, columnsIn(f, start, room - stringWidth(f, tailOf(from, tail)))), true, tail};
}

// What of pip `pip`'s name shows in `room` px: its start, or, where
// another shown one's (`order`) would read the same, its start and its end. A
// name that came cut at its end has none to show, and keeps its start; one
// cut in its middle keeps the end, which tells it from another.
Fit shownName(const Strip& s, const int* order, int n, int pip, int room) {
  const Font& f = nameFont();
  const char* name = rowName(s, pip);
  const Fit fit = fitName(f, name, room);
  bool came;
  uncut(name, came);
  if (!fit.cut || came) return fit;
  if (const size_t head = beforeCut(name); name[head]) return keepEnd(f, name, name + head + kDotsBytes, head, room);
  for (int k = 0; k < n; ++k) {
    if (order[k] == pip) continue;
    const char* its = rowName(s, order[k]);
    const Fit theirs = fitName(f, its, room);
    const size_t head = beforeCut(its);
    const bool alike = its[head] ? !std::strncmp(name, its, head)
                                 : theirs.cut && theirs.keep == fit.keep && std::strcmp(name, its) &&
                                       !std::strncmp(name, its, size_t(bytesOf(name, fit.keep)));
    if (!alike) continue;
    // The longest end of whole words that fits, as the Mac cuts them.
    const int most = room - stringWidth(f, kDots);
    for (const char* p = name + 1; *p; ++p) {
      if (p[-1] != ' ' && p[-1] != '-') continue;
      if (stringWidth(f, p) <= most) return keepEnd(f, name, p, size_t(p - name), room);
    }
    return fitMiddle(f, name, room);
  }
  return fit;
}

}  // namespace

// The rows the font's printable glyphs ever ink, top and bottom: a name in
// the row is clear of the corners by them.
void inkRows(const Font& f, int& top, int& bottom) {
  top = f.h, bottom = 0;
  GlyphRow scratch;
  for (int g = 1; g < f.count; ++g)
    for (int y = 0; y < f.h; ++y) {
      const uint8_t* row = glyphRow(f, g, y, scratch);
      for (int b = 0; b < (cellOf(f, g) + 1) / 2; ++b)
        if (row[b]) top = std::min(top, y), bottom = std::max(bottom, y + 1);
    }
}

void inkSides(const Font& f, const char* text, int& left, int& right) {
  left = right = 0;
  int first = -1, last = -1;
  for (const char* p = text; *p;) {
    const int g = nextGlyph(p);
    if (g < 0) break;
    if (first < 0) first = g;
    last = g;
  }
  if (first < 0) return;
  // The first and last px a glyph inks, from its advance's start.
  auto ink = [&](int g, int& from, int& to) {
    const int w = cellOf(f, g), pad = padOf(f, g);
    from = w, to = 0;
    GlyphRow scratch;
    for (int y = 0; y < f.h; ++y) {
      const uint8_t* row = glyphRow(f, g, y, scratch);
      for (int x = 0; x < w; ++x)
        if ((x % 2 ? row[x / 2] & 0x0F : row[x / 2] >> 4) > 3) from = std::min(from, x), to = std::max(to, x + 1);
    }
    from -= pad, to -= pad;
    return advanceOf(f, g);
  };
  int from, to;
  ink(first, from, to);
  left = from < to ? from : 0;
  const int w = ink(last, from, to);
  right = from < to ? w - to : 0;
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
  return kind == 'f' ? MiniPose::kFailed : kind == 'l' || kind == 's' ? MiniPose::kWaiting : MiniPose::kIdle;
}

RowLayout::RowLayout(const Strip& s, int width, int height, int cornerRadius)
    : w(width), h(height), corner(cornerRadius) {
  miniSize(Surface{w, h, nullptr, corner}, miniW, miniH);
  // Every agent the Mac sent, the front one too, in the order sent, which it
  // keeps from one state to the next: like tabs, nothing an agent does and no
  // pick moves another. With one agent in all, no row.
  const int pips = std::min(s.pipCount, int(Strip::kPips)), all = std::max(s.total, pips);
  if (all < 2) return;
  int order[Strip::kPips], n = pips;
  for (int i = 0; i < pips; ++i) order[i] = i;
  // Too many: the last plain ones go into "+N", then the front one if it is
  // plain, then the last that need you.
  const int room = all > std::min(pips, kRowParts) ? kRowParts - 1 : kRowParts;
  while (n > room) {
    int drop = -1;
    for (int step = 0; step < 3 && drop < 0; ++step)
      for (int k = n - 1; k >= 0 && drop < 0; --k)
        if (step == 2 || (!pipAsks(s.pipKind[order[k]]) && (step || order[k] != s.watch))) drop = k;
    for (int k = drop; k + 1 < n; ++k) order[k] = order[k + 1];
    --n;
  }
  more = all - n;
  // "+N" says so when one it stands for needs you.
  for (int i = 0; i < pips; ++i) moreAsks |= pipAsks(s.pipKind[i]) && std::find(order, order + n, i) == order + n;
  const int parts = n + (more ? 1 : 0), nameRoom = u(parts > kRoomy ? kTightNameRoom : kNameRoom);
  pitch = u(parts > kRoomy ? kTightPitch : kPitch);
  // A part's middle, and its finger's box: down to the panel's foot, up to
  // the bar's top, half way to its neighbours, the ends to the panel's sides.
  auto middleOf = [&](int i) { return w / 2 + (2 * i - parts + 1) * pitch / 2; };
  auto hitOf = [&](int i) {
    return Box{i ? middleOf(i) - pitch / 2 : 0, barTop(), i < parts - 1 ? middleOf(i + 1) - pitch / 2 : w, h};
  };
  const Font& f = nameFont();
  for (; count < n; ++count) {
    Item& it = items[count];
    const int x = middleOf(count);
    it.pip = order[count];
    it.asks = pipAsks(s.pipKind[it.pip]), it.front = it.pip == s.watch;
    it.name = shownName(s, order, n, it.pip, nameRoom);
    const int nameW = fitWidth(f, rowName(s, it.pip), it.name), wide = std::max(miniW, nameW);
    it.miniX = x - miniW / 2, it.miniY = rowTop();
    it.nameX = x - nameW / 2, it.nameY = it.miniY + miniH + u(3);
    it.box = {x - wide / 2, it.miniY, x - wide / 2 + wide, it.nameY + f.h};
    it.hit = hitOf(count);
  }
  if (more) {
    const int x = middleOf(n), mw = u(kMoreW), mh = u(kMoreH), y = middle() - mh / 2;
    moreBox = {x - mw / 2, y, x - mw / 2 + mw, y + mh};
    moreHit = hitOf(n);
  }
}

int RowLayout::at(int x, int y) const {
  auto in = [&](const Box& b) { return x >= b.x0 && x < b.x1 && y >= b.y0 && y < b.y1; };
  for (int i = 0; i < count; ++i)
    if (in(items[i].hit)) return items[i].pip;
  if (more && in(moreHit)) return kMore;
  return -1;
}

namespace {
// Whether a finish's thread is the one the strip names `who`, either cut.
bool finishNames(const char* who, const DoneShow& d) {
  const char* name = d.thread && *d.thread ? d.thread : d.agent;
  // One the Mac cut in its middle keeps its start and its end.
  if (const char* mid = std::strstr(who, "\xE2\x80\xA6"); mid && mid[3]) {
    const size_t head = size_t(mid - who), tail = std::strlen(mid + 3), n = std::strlen(name);
    return n >= head + tail && !std::strncmp(who, name, head) && !std::strcmp(mid + 3, name + n - tail);
  }
  bool cutA, cutB;
  const size_t a = uncut(who, cutA), b = uncut(name, cutB);
  if (!cutA && !cutB && a != b) return false;
  return !std::strncmp(who, name, std::min(a, b)) && (!cutA || a <= b) && (!cutB || b <= a);
}
}  // namespace

bool finishIsFront(const Strip& s, const DoneShow& d) {
  if (!d.shows()) return false;
  if (s.pipCount < 1 || !s.who || !*s.who) return true;
  return finishNames(s.who, d);
}

int finishInRow(const Strip& s, const RowLayout& row, const DoneShow& d) {
  if (!d.shows() || !d.inRow) return -1;
  for (int i = 0; i < row.count; ++i) {
    const RowLayout::Item& it = row.items[i];
    const char* name = rowName(s, it.pip);
    if (!it.front && !it.asks && *name && finishNames(name, d)) return it.pip;
  }
  return -1;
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
  // Its phrase, the first that applies: needs you, a finish, a request put
  // off, work, rest.
  l.asks = s.agent || pipAsks(kind);
  const char* phrase = "resting";
  bool work = false;
  l.phraseInk = grey;
  if (l.asks) {
    const char* words = facts.unknownAsk ? "needs you" : askWords(s.agent ? s.attnKind : kind);
    phrase = words ? words : "needs you";
    l.phraseInk = rgb565(kAmberRgb);
    l.dot = l.phraseInk;
  } else if (facts.finish || kind == 'd' || kind == 'f' || kind == 'a' || kind == 's') {
    const Outcome o = facts.finish  ? facts.outcome
                      : kind == 'd' ? Outcome::kSuccess
                      : kind == 'f' ? Outcome::kFailure
                                    : Outcome::kNone;
    if (o == Outcome::kSuccess)
      phrase = "done", l.phraseInk = rgb565(kSageRgb);
    else if (o == Outcome::kFailure)
      phrase = "failed", l.phraseInk = rgb565(kClayRgb);
    else
      phrase = kind == 's' ? kStoppedShort : "replied";
  } else if (kind == 'l') {
    phrase = kStillWaiting;
    l.phraseInk = l.dot = kPutOffInk;
  } else if (pipWorks(kind) || (!watched && (s.busy > 0 || workAlone))) {
    work = true;
    if (facts.term && *facts.term)
      phrase = facts.term, l.phraseInk = facts.termInk ? facts.termInk : grey;
    else
      phrase = "working";
  }
  // The room: inside the panel's corners on the text's rows, and the
  // capsule's, less the dot and the gaps.
  // With no name there is no dot: it would say nothing.
  const bool named = l.name && *l.name;
  const int dot = named ? kHeadDot : 0, dotGap = named ? 14 : 0;
  constexpr int kPad = 18;
  l.textY = h * kHeadMiddle / 410 - f.h / 2;
  const int capTop = h * kHeadCapsuleTop / 410, capH = h * kHeadCapsuleH / 410;
  // The text's own rows, those its glyphs ink, against the corners.
  static int inkTop = -1, inkBottom = 0;
  if (inkTop < 0) inkRows(f, inkTop, inkBottom);
  const int textLeft = leftLimit(w, h, corner, l.textY + inkTop, l.textY + inkBottom);
  const int left =
      l.asks ? std::max(textLeft, leftLimit(w, h, corner, capTop, capTop + capH, capH / 2) + kPad) : textLeft;
  const int room = w - 2 * left - dot - dotGap - (named ? f.col : 0);
  const int n = named ? stringWidth(f, l.name) : 0;
  // A state's words are whole, and the name has the rest. A work's term
  // and its to-do list (" · 3/7", always whole) leave the name kNameKeeps
  // px, or all it needs; the term has the rest: too long, a file's
  // name loses its extension before it's cut (fitTerm), then it's cut at a
  // word with "…", and the to-do list follows the cut.
  char todo[24] = "";
  if (work && s.todoTotal > 0) std::snprintf(todo, sizeof todo, " \xC2\xB7 %d/%d", s.todoDone, s.todoTotal);
  const int todoW = stringWidth(f, todo);
  if (work && phrase == facts.term) {
    const int p = stringWidth(f, phrase) + todoW;
    int nameRoom = n + p <= room ? n : std::min(n, std::max(kNameKeeps, room - p));
    // A name cut at a word leaves the rest of its room to the term.
    if (named) l.nameFit = fitName(f, l.name, nameRoom), nameRoom = fitWidth(f, l.name, l.nameFit);
    const int termRoom = room - nameRoom - todoW;
    char fitted[Stream::kDoingBytes];
    const char* term = fitTerm(facts.term, f, termRoom, fitted);
    const Fit fit = fitText(f, term, termRoom);
    // The cut written into the phrase, so the to-do list can follow it.
    // No room for even its verb beside the to-do list: the list alone.
    const char* space = std::strchr(term, ' ');
    if (todo[0] && fit.cut && space && fit.keep < int(space - term))
      std::snprintf(l.phrase, sizeof l.phrase, "%s", todo + 4);
    else
      std::snprintf(l.phrase, sizeof l.phrase, "%.*s%s%s", bytesOf(term, fit.keep), term, fit.cut ? "\xE2\x80\xA6" : "",
                    todo);
    // What the phrase leaves goes back to the name.
    if (named) l.nameFit = fitName(f, l.name, room - stringWidth(f, l.phrase));
  } else {
    std::snprintf(l.phrase, sizeof l.phrase, "%s%s", phrase, todo);
    if (named) l.nameFit = fitName(f, l.name, room - stringWidth(f, l.phrase));
  }
  l.phraseFit = {glyphCount(l.phrase), false};
  if (!named && l.phrase[0] >= 'a' && l.phrase[0] <= 'z') l.phrase[0] -= 'a' - 'A';
  const int nameW = named ? fitWidth(f, l.name, l.nameFit) : 0, phraseW = stringWidth(f, l.phrase);
  l.width = dot + dotGap + nameW + (nameW && phraseW ? f.col : 0) + phraseW;
  const int x0 = (w - l.width) / 2 + dx;
  l.dotX = x0 + dot / 2, l.nameX = x0 + dot + dotGap, l.phraseX = l.nameX + nameW + (nameW ? f.col : 0);
  l.capsule = {x0 - kPad, capTop, x0 + l.width + kPad, capTop + capH};
  return l;
}

}  // namespace render::gel
