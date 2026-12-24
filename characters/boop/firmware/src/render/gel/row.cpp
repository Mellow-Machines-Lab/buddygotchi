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

// The columns a capsule's name has: at least its ask's words' over it.
int askColumns(const Strip& s, int pip, bool terse, int nameCols) {
  return terse ? nameCols : std::max(glyphCount(askWords(s.pipKind[pip])), kNameCols);
}

// What of a capsule's name shows: its start, or, where another capsule's of
// `order` would read the same, its start and its end. A name that came cut
// has no end to show, and keeps its start.
Fit askName(const Strip& s, const int* order, int n, int pip, bool terse, int nameCols) {
  const char* name = rowName(s, pip);
  const int cols = askColumns(s, pip, terse, nameCols);
  const Fit fit = fitName(name, cols);
  bool came;
  uncut(name, came);
  if (!fit.cut || came) return fit;
  for (int k = 0; k < n; ++k) {
    const int other = order[k];
    if (other == pip || !pipAsks(s.pipKind[other])) continue;
    const char* its = rowName(s, other);
    const Fit theirs = fitName(its, askColumns(s, other, terse, nameCols));
    if (theirs.cut && theirs.keep == fit.keep && std::strcmp(name, its) &&
        !std::strncmp(name, its, size_t(bytesOf(name, fit.keep))))
      return fitMiddle(name, cols);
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
      for (int b = 0; b < (f.w + 1) / 2; ++b)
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
  // The first and last column a glyph inks, of its cell's.
  auto ink = [&](int g, int& from, int& to) {
    const int w = f.w * columns(g);
    from = w, to = 0;
    GlyphRow scratch;
    for (int y = 0; y < f.h; ++y) {
      const uint8_t* row = glyphRow(f, g, y, scratch);
      for (int x = 0; x < w; ++x)
        if ((x % 2 ? row[x / 2] & 0x0F : row[x / 2] >> 4) > 3) from = std::min(from, x), to = std::max(to, x + 1);
    }
    return w;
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
  // Every agent the Mac sent, the front one too: the ones that need you
  // first, so none has to be hunted for, then the rest, each in the order
  // sent, which the Mac keeps from one state to the next. Like tabs, picking
  // another moves nothing; only a request starting or ending moves its
  // agent. With one agent in all, no row.
  const int pips = std::min(s.pipCount, int(Strip::kPips)), all = std::max(s.total, pips);
  int order[Strip::kPips], n = 0;
  for (bool asks : {true, false})
    for (int i = 0; i < pips; ++i)
      if (pipAsks(s.pipKind[i]) == asks) order[n++] = i;
  count = 0, more = 0;
  if (all < 2) return;
  // Too many to fit: the last plain ones go first, never the front one or
  // one that needs you. Still too wide, the capsules go short, the small
  // Boop and the name without the ask's words, and then, if need be, the
  // front one goes if it is plain, as the top line names it, so one that
  // needs you never hides behind "+N" while a plain one shows; still too
  // wide, the short capsules' names are cut further; then the last that
  // need you. What stays keeps its order, each as far apart as the room
  // lets them be.
  auto keeps = [&](int pip, int step) {
    const bool front = pip == s.watch, asks = pipAsks(s.pipKind[pip]);
    return step == 0 ? front || asks : step == 1 ? asks : front;
  };
  const int sent = n;
  int whole[Strip::kPips];
  std::copy(order, order + n, whole);
  // Passes: whole capsules; short ones; short ones with their names cut
  // further. Each pass may drop what the one before kept: plain ones, then
  // the front one if plain, and only in the last an agent that needs you.
  for (int pass = 0; pass < 3; ++pass) {
    terse = pass > 0, askNameCols = pass == 2 ? kTightNameCols : kNameCols, n = sent;
    std::copy(whole, whole + sent, order);
    for (;;) {
      for (int g = kRowGapMost; g >= kRowGapLeast; g -= 4)
        if (place(s, order, n, all - n, g, g > kRowGapLeast)) {
          // "+N" says so when one it stands for needs you.
          for (int i = 0; i < pips; ++i) {
            bool shown = false;
            for (int k = 0; k < n; ++k) shown |= order[k] == i;
            moreAsks |= !shown && pipAsks(s.pipKind[i]);
          }
          return;
        }
      int drop = -1;
      for (int step = 0; step <= pass && drop < 0; ++step)
        for (int k = n - 1; k >= 0 && drop < 0; --k)
          if (!keeps(order[k], step)) drop = k;
      if (drop < 0) break;
      for (int k = drop; k + 1 < n; ++k) order[k] = order[k + 1];
      --n;
    }
  }
  count = 0, more = 0;
}

bool RowLayout::place(const Strip& s, const int* order, int n, int left, int g, bool centred) {
  const Font& f = nameFont();
  const int top = rowTop(), mid = middle();
  // A name clear of the corners by the rows its glyphs ink.
  static int inkTop = -1, inkBottom = 0;
  if (inkTop < 0) inkRows(f, inkTop, inkBottom);
  // Each part laid out from x 0, in a slot at least a finger's width with
  // its gap and what it draws centred in it; then the whole moved to where
  // it's clear of the panel's corners, centred: the least and most the move
  // may be.
  int x = 0, least = -(1 << 20), most = 1 << 20;
  int slots[Strip::kPips + 1][2], parts = 0;
  auto clear = [&](Box b, int radius) {
    const int limit = leftLimit(w, h, corner, b.y0, b.y1, radius);
    least = std::max(least, limit - b.x0), most = std::min(most, w - limit - b.x1);
  };
  // A slot for something `wide` across: where it starts in it.
  auto slot = [&](int wide) {
    const int room = std::max(wide, kHitLeast - g);
    slots[parts][0] = x, slots[parts][1] = x + room, ++parts;
    const int at = x + (room - wide) / 2;
    x += room + g;
    return at;
  };
  count = 0;
  for (int k = 0; k < n; ++k) {
    Item& it = items[count++];
    it = Item{};
    it.pip = order[k];
    it.asks = pipAsks(s.pipKind[it.pip]);
    it.front = it.pip == s.watch;
    const char* name = rowName(s, it.pip);
    if (it.asks) {
      const char* ask = askWords(s.pipKind[it.pip]);
      const int askCols = terse ? 0 : glyphCount(ask);
      it.name = askName(s, order, n, it.pip, terse, askNameCols);
      const int textW = std::max(askCols, it.name.cols()) * f.w, tall = u(kAskH);
      const int body = miniW - 2 * kMiniSide;
      const int width = kAskInset + body + kAskTextGap + textW + kAskEnd;
      const int x0 = slot(width);
      it.box = {x0, mid - tall / 2, x0 + width, mid - tall / 2 + tall};
      it.miniX = x0 + kAskInset - kMiniSide, it.miniY = mid - miniH / 2 - kMiniLow;
      it.nameX = x0 + kAskInset + body + kAskTextGap, it.nameY = terse ? mid - f.h / 2 : mid - f.h + u(1);
      it.askY = mid + u(1);
      clear(it.box, tall / 2);
    } else {
      it.name = fitName(name, kNameCols);
      const int nameW = it.name.cols() * f.w;
      const int width = std::max(miniW, nameW), x0 = slot(width);
      it.miniX = x0 + (width - miniW) / 2, it.miniY = top;
      it.nameX = x0 + (width - nameW) / 2, it.nameY = top + miniH - u(1);
      it.box = {x0, top, x0 + width, it.nameY + f.h};
      clear({it.miniX + kMiniSide, top, it.miniX + miniW - kMiniSide, top + miniH}, 0);
      clear({it.nameX, it.nameY + inkTop, it.nameX + nameW, it.nameY + inkBottom}, 0);
    }
  }
  more = left > 0 ? left : 0;
  if (more) {
    const int d = u(kMoreDisk), x0 = slot(d);
    moreBox = {x0, mid - d / 2, x0 + d, mid - d / 2 + d};
    clear(moreBox, d / 2);
  }
  if (parts) x -= g;
  const int centre = (w - x) / 2;
  if (least > most || (centred && (centre < least || centre > most))) return false;
  const int dx = std::clamp(centre, least, most);
  gap = g;
  auto move = [&](Box& b) { b.x0 += dx, b.x1 += dx; };
  for (int i = 0; i < count; ++i) {
    Item& it = items[i];
    move(it.box);
    it.miniX += dx, it.nameX += dx;
  }
  if (more) move(moreBox);
  // A finger's box: down to the panel's foot and up to the bar's top, and
  // across its slot and half the gaps beside it, the ends to the panel's
  // sides.
  for (int i = 0; i < parts; ++i) {
    Box& hit = i < count ? items[i].hit : moreHit;
    const int x0 = i == 0 ? 0 : slots[i][0] + dx - g / 2;
    const int x1 = i == parts - 1 ? w : slots[i][1] + dx + (g - g / 2);
    hit = {x0, barTop(), x1, h};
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
  } else if (kind == 'l') {
    phrase = kStillWaiting;
  } else if (pipWorks(kind) || (!watched && (s.busy > 0 || workAlone))) {
    work = true;
    if (facts.term && *facts.term)
      phrase = facts.term, l.phraseInk = facts.termInk ? facts.termInk : grey;
    else
      phrase = "working";
  }
  // The room: inside the panel's corners on the text's rows, and the
  // capsule's, less the dot and the gaps.
  constexpr int kDot = 11, kDotGap = 14, kPad = 18;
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
  // and its to-do list (" · 3/7", always whole) leave the name kNameKeeps
  // columns, or all it needs; the term has the rest: too long, a file's
  // name loses its extension before it's cut (fitTerm), then it's cut at a
  // word with "…", and the to-do list follows the cut.
  char todo[24] = "";
  if (work && s.todoTotal > 0) std::snprintf(todo, sizeof todo, " \xC2\xB7 %d/%d", s.todoDone, s.todoTotal);
  const int todoCols = glyphCount(todo);
  if (work && phrase == facts.term) {
    const int p = glyphCount(phrase) + todoCols;
    int nameCols = n + p <= cols ? n : std::min(n, std::max(kNameKeeps, cols - p));
    // A name cut at a word leaves its last columns to the term.
    if (named) l.nameFit = fitName(l.name, nameCols), nameCols = l.nameFit.cols();
    const int termCols = cols - nameCols - todoCols;
    char fitted[Stream::kDoingBytes];
    const char* term = fitTerm(facts.term, f, termCols * f.w, fitted);
    const Fit fit = fitText(term, termCols);
    // The cut written into the phrase, so the to-do list can follow it.
    std::snprintf(l.phrase, sizeof l.phrase, "%.*s%s%s", bytesOf(term, fit.keep), term, fit.cut ? "\xE2\x80\xA6" : "",
                  todo);
  } else {
    std::snprintf(l.phrase, sizeof l.phrase, "%s%s", phrase, todo);
    if (named) l.nameFit = fitName(l.name, cols - glyphCount(l.phrase));
  }
  l.phraseFit = {glyphCount(l.phrase), false};
  const int nameW = l.nameFit.cols() * f.w, phraseW = l.phraseFit.cols() * f.w;
  l.width = kDot + kDotGap + nameW + (nameW && phraseW ? f.w : 0) + phraseW;
  const int x0 = (w - l.width) / 2 + dx;
  l.dotX = x0 + kDot / 2, l.nameX = x0 + kDot + kDotGap, l.phraseX = l.nameX + nameW + (nameW ? f.w : 0);
  l.capsule = {x0 - kPad, capTop, x0 + l.width + kPad, capTop + capH};
  return l;
}

}  // namespace render::gel
