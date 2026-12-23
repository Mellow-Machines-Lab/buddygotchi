// Speech that comes as it plays: the Mac's line, made on the Mac and sent
// over the link (linkkit's `stream`, channel "voice") in IMA ADPCM blocks,
// a few kB a second. The main loop puts each block in a ring as it comes;
// the sound's task decodes it, resamples it to kOutRate through a short
// low-pass filter and mixes it in, at 16 bits, at the board's volume. It starts once the
// main loop says enough has come (mayStart), pauses with a short fade when
// the blocks run out before the end (an underrun) and goes on once a few
// have come again, and a newer stream, a cut or a `say` stops it with a
// fade. Pure C++: one writer (the main loop) and one reader (the sound's
// task), joined by atomics, so tests and the simulator build it too.
#pragma once
#include <atomic>
#include <cstddef>
#include <cstdint>

namespace voice {

// IMA ADPCM in Microsoft's WAV block layout: a 4-byte header (the first
// sample, int16 little-endian, then the step index), then a 4-bit code
// for each sample after it, the low nibble first.
namespace adpcm {
constexpr size_t kHeader = 4;
// The samples in a block of `bytes`; 0 for one too short to have any.
inline uint32_t blockSamples(size_t bytes) { return bytes < kHeader ? 0 : 1 + 2 * uint32_t(bytes - kHeader); }
// Decodes one block into `out`, which has room for blockSamples(n).
// Returns how many it wrote: 0 for a block that isn't one.
uint32_t decode(const uint8_t* block, size_t n, int16_t* out);
}  // namespace adpcm

class Stream {
 public:
  // A block's most bytes (linkkit's kMaxStreamPart), and the ring's blocks:
  // about 10 s of 16 kHz speech in 324-byte blocks.
  static constexpr size_t kBlockMax = 384;
  static constexpr uint32_t kSlots = 256;
  static constexpr uint32_t kMinRate = 8000, kMaxRate = 24000;
  // The resampler's taps: the source samples each output sample is made of.
  static constexpr int kTaps = 16;
  // How much must have come before it starts, and before it goes on
  // after an underrun.
  static constexpr uint32_t kPrerollMs = 300, kResumeMs = 150;
  // The ring's bytes for `slots` blocks.
  static size_t bytesFor(uint32_t slots = kSlots);

  // Whether a stream may start: its end has come, or kPrerollMs of it has
  // and, at the rate its bytes have been coming (`got` in `elapsedMs`),
  // the rest will come before it is needed (with a margin). `size` is its
  // whole length, 0 when unknown (then the preroll alone); `bytesPerSec`
  // how fast it plays.
  static bool mayStart(uint32_t got, uint32_t size, uint32_t elapsedMs, uint32_t bytesPerSec, bool ended);

  // The ring's memory, kept for good: without it the board takes no streams.
  void attach(void* mem, uint32_t slots = kSlots);
  bool ready() const { return slots_ != nullptr; }

  // ---- The main loop's side.
  // A new stream at `rate` samples a second: its number. Whatever plays stops.
  uint32_t open(uint32_t rate);
  // One block of it; false when the ring is full (it's dropped).
  bool push(uint32_t gen, const uint8_t* block, size_t n);
  void go(uint32_t gen);    // it may start
  void end(uint32_t gen);   // no more blocks: it plays what it has, then finishes
  void stop(uint32_t gen);  // it stops now, with a fade
  void volume(uint8_t vol) { vol_.store(vol > 10 ? 10 : vol, std::memory_order_relaxed); }
  // A stream the sound has finished with, since the last call.
  struct Played {
    uint32_t gen = 0;
    uint32_t underruns = 0;
    uint32_t ms = 0;  // how long it sounded, at kOutRate
    bool cut = false;
  };
  bool finished(Played& p);
  // It's loud now: the mouth is open.
  bool loud() const { return loud_.load(std::memory_order_relaxed); }

  // ---- The sound task's side.
  // Mixes the stream into `n` 16-bit samples at kOutRate (0 is silence).
  // True while one is playing, which the effects go under.
  bool mix(int16_t* out, size_t n);
  // Waiting for enough to start, playing or paused: the amp stays on.
  bool busy() const { return state_ != kIdle; }
  // A `say` started: the stream playing gives way, cut.
  void giveWay();
  // True once each time a stream starts to sound: a `say` gives way to it.
  bool takeStarted() {
    bool s = started_;
    started_ = false;
    return s;
  }

 private:
  enum State : uint8_t { kIdle, kWaiting, kPlaying, kPaused };
  struct Slot {
    uint32_t gen;
    uint16_t rate, n;
    uint8_t d[kBlockMax];
  };
  bool nextSample(int& s);
  bool advance();
  int resampled() const;
  bool popBlock();
  void finish(bool cut);
  void fadeOut();
  uint32_t resumeBlocks() const;

  Slot* slots_ = nullptr;
  uint32_t nSlots_ = 0;
  // Written by the main loop.
  std::atomic<uint32_t> head_{0};
  std::atomic<uint32_t> want_{0}, go_{0}, end_{0}, stop_{0};
  std::atomic<uint8_t> vol_{6};
  uint32_t lastGen_ = 0;
  uint16_t rate_ = 16000;  // the newest stream's
  uint32_t seen_ = 0;      // the reports read
  // Written by the sound's task.
  std::atomic<uint32_t> tail_{0};
  std::atomic<bool> loud_{false};
  std::atomic<uint32_t> doneSeq_{0};
  Played done_;
  uint32_t cur_ = 0;
  State state_ = kIdle;
  bool started_ = false;
  int16_t pcm_[1 + 2 * (kBlockMax - adpcm::kHeader)];
  uint32_t pcmN_ = 0, pcmAt_ = 0, blockSamples_ = 0;
  uint32_t step_ = 0, frac_ = 0;  // source samples per output sample, 16.16
  // The source samples around the output: it is between [kTaps/2 - 1]
  // and [kTaps/2], frac_ of the way.
  int16_t taps_[kTaps] = {};
  uint32_t flushed_ = 0;         // silent samples fed after the end, to play it all
  int env_ = 0;                  // 0-256: fades in as it starts or goes on
  int last_ = 0, fadeFrom_ = 0;  // the last sample out, and what fades from a stop
  uint32_t fade_ = 0;
  uint32_t underruns_ = 0, played_ = 0;
};

}  // namespace voice
