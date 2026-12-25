// The agents' list on the gel (render/drawer.h's drawer): a sheet rides up
// from the bar, its header saying how many agents there are and how many
// need you, with a round close button, and under it two columns of cells,
// each an agent's small Boop, its name and what it does now. Boop has made
// room: it peeks in, small, over the sheet.
#pragma once
#include <algorithm>

#include "render/drawer.h"
#include "render/gel/finish.h"
#include "render/gel/mini.h"
#include "render/screens.h"
#include "render/surface.h"

namespace render::gel {

// Where things are, on a surface w × h (the AMOLED's 502 × 410, its
// corners rounded by `corner`), in its pixels. Cell i is in row i / 2,
// column i % 2, in the Mac's order; the list scrolls by rows.
struct DrawerLayout {
  // The cells fade into the sheet over the panel's last kFadeRows.
  static constexpr int kFadeRows = 24;
  int w, h, corner;
  DrawerLayout(int width, int height, int cornerRadius);
  // A length laid out for the 410 rows of the AMOLED, on this surface.
  int u(int v) const { return v * h / 410; }
  // The sheet's top edge: the bar's when shut, open low enough that three
  // rows of cells, the six the Mac sends at once, fill the glass under
  // the header.
  int restTop() const;
  int openTop() const { return u(108); }
  int top(int open) const { return restTop() + (openTop() - restTop()) * open / 1000; }
  // The header's middle, and the cells' top, scrolled by none.
  int headerMiddle(int open) const { return top(open) + u(25); }
  int listTop(int open) const { return top(open) + u(50); }
  // A cell: 72 px tall, 12 apart either way, two to a row, a finger's size
  // either way.
  int cellH() const { return u(72); }
  int pitch() const { return cellH() + u(12); }
  int gap() const { return 12; }
  int margin() const;
  int cellW() const { return (w - 2 * margin() - gap()) / 2; }
  int cellX(int i) const { return margin() + (i % 2) * (cellW() + gap()); }
  int cellTop(int open, int i) const { return listTop(open) + i / 2 * pitch(); }
  // The rows of cells a list of `total` takes.
  static int rows(int total) { return (std::max(0, total) + 1) / 2; }
  // How many rows the glass shows whole, open, and how far a list of
  // `total` scrolls, canvas px, to bring its last row to the screenful's
  // last place.
  int fits() const { return (h - listTop(1000) + u(8)) / pitch(); }
  int scrollMax(int total) const { return scrolledBy(std::max(0, rows(total) - fits())); }
  // The scroll, canvas px, that brings row r to the top, and the nearest
  // such to `scroll`; a scroll in this surface's px.
  int scrolledBy(int r) const { return r * pitch() * 240 / h; }
  int snap(int scroll) const { return scrolledBy((px(scroll) + pitch() / 2) / pitch()); }
  int px(int scroll) const { return scroll * h / 240; }
  // The first and last cells any of which shows, scrolled as `d` is (none
  // when last < first).
  void shown(const Drawer& d, int& first, int& last) const;
  // The canvas's 320 × 240, as the panel's touch reads it, in this
  // surface's pixels.
  int nativeX(int canvasX) const { return canvasX * w / 320; }
  int nativeY(int canvasY) const { return canvasY * h / 240; }
  // How far a finger moves, canvas px, to pull the sheet from shut to open.
  int travel() const { return (restTop() - openTop()) * 240 / h; }
  // The session under the canvas point x, y with the list open, by its
  // place in the list (whether or not its cell has come), or -1. A gap
  // between cells counts to the nearer.
  int rowAt(const Drawer& d, int canvasX, int canvasY) const;
  // The close button: its middle and radius, and whether the canvas point
  // x, y is on it, open (a finger's 72 × 64 around it).
  static constexpr int kCloseRadius = 18;
  int closeX() const { return w - margin() - kCloseRadius; }
  bool closeAt(int canvasX, int canvasY) const;
};

// Where the body is over the sheet: smaller and further up as it opens, its
// crown off the top; and whether the sheet has the desk by now, so the body
// is drawn alone, with no desk, props or marks.
struct DrawerPose {
  FinishPose move;
  bool alone = false;
  // How much of the screen it comes up over still shows, 255 to 0 over the
  // first kDrawerCovers of its way; and how much of where a scene had Boop
  // look, thousandths.
  int shows = 0, looks = 0;
};
constexpr int kDrawerCovers = 200;
// `from`: where Boop stood, by a card's picture or in a scene, or home.
DrawerPose drawerPose(const Surface& s, const Drawer& d, const FinishPose& from = {});

// The cells' small Boops: the poses of the cells that show, first to last,
// each its sprite slot (render/gel/mini.h), as paintDrawer draws them; how
// many.
int drawerPoses(const Surface& s, const Drawer& d, MiniPose* poses);
// The sheet, its header (the agents, how many need you, from `strip`'s
// pips, and the close button) and cells. All the way open it's kept as a
// lane is (Surface::laneKey), under `key`: the surface's own already, only
// the cells whose small Boop moved are drawn again.
void paintDrawer(Surface& s, const Drawer& d, const Strip& strip, uint32_t key);
// What the sheet shows, but for its small Boops: 0 while it opens or shuts.
uint32_t drawerKey(const Drawer& d, const Strip& strip);

}  // namespace render::gel
