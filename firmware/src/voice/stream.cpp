#include "voice/stream.h"

#include <cstring>

#include "voice/player.h"

namespace voice {

namespace adpcm {

namespace {

constexpr int16_t kSteps[89] = {
    7,    8,     9,     10,    11,    12,    13,    14,    16,    17,    19,    21,    23,    25,   28,
    31,   34,    37,    41,    45,    50,    55,    60,    66,    73,    80,    88,    97,    107,  118,
    130,  143,   157,   173,   190,   209,   230,   253,   279,   307,   337,   371,   408,   449,  494,
    544,  598,   658,   724,   796,   876,   963,   1060,  1166,  1282,  1411,  1552,  1707,  1878, 2066,
    2272, 2499,  2749,  3024,  3327,  3660,  4026,  4428,  4871,  5358,  5894,  6484,  7132,  7845, 8630,
    9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767};
constexpr int8_t kIndex[16] = {-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8};

}  // namespace

uint32_t decode(const uint8_t* block, size_t n, int16_t* out) {
  const uint32_t samples = blockSamples(n);
  if (!samples || block[2] > 88) return 0;
  int pred = int16_t(block[0] | block[1] << 8);
  int index = block[2];
  out[0] = int16_t(pred);
  uint32_t k = 1;
  for (size_t i = kHeader; i < n; ++i) {
    for (int half = 0; half < 2; ++half) {
      const int code = half ? block[i] >> 4 : block[i] & 15;
      const int step = kSteps[index];
      int diff = step >> 3;
      if (code & 4) diff += step;
      if (code & 2) diff += step >> 1;
      if (code & 1) diff += step >> 2;
      pred += code & 8 ? -diff : diff;
      pred = pred < -32768 ? -32768 : pred > 32767 ? 32767 : pred;
      index += kIndex[code];
      index = index < 0 ? 0 : index > 88 ? 88 : index;
      out[k++] = int16_t(pred);
    }
  }
  return k;
}

}  // namespace adpcm

namespace {

// A stop or a pause fades from where it was to silence over 4 ms, and a
// start or a resume fades in as fast: a step in one sample clicks.
constexpr uint32_t kFade = kOutRate * 4 / 1000;
constexpr int kEnvStep = 256 / int(kFade) + 1;
// Louder than this, the mouth is open (of int16's 32767).
constexpr int kLoud = 2500;

}  // namespace

size_t Stream::bytesFor(uint32_t slots) { return size_t(slots) * sizeof(Slot); }

bool Stream::mayStart(uint32_t got, uint32_t size, uint32_t elapsedMs, uint32_t bytesPerSec, bool ended) {
  if (ended || (size && got >= size)) return true;
  if (!bytesPerSec || uint64_t(got) * 1000 < uint64_t(bytesPerSec) * kPrerollMs) return false;
  if (!size || !elapsedMs) return size == 0;
  // The rest comes in (size - got) / (got / elapsed) s; it is all needed
  // by size / bytesPerSec s from the start. Start once the first is at
  // most 85% of the second.
  return uint64_t(size - got) * elapsedMs * bytesPerSec * 100 <= uint64_t(size) * got * 85 * 1000;
}

void Stream::attach(void* mem, uint32_t slots) {
  slots_ = static_cast<Slot*>(mem);
  nSlots_ = mem ? slots : 0;
}

uint32_t Stream::open(uint32_t rate) {
  rate_ = uint16_t(rate < kMinRate ? kMinRate : rate > kMaxRate ? kMaxRate : rate);  // each block carries it
  const uint32_t gen = ++lastGen_;
  want_.store(gen, std::memory_order_release);
  return gen;
}

bool Stream::push(uint32_t gen, const uint8_t* block, size_t n) {
  if (!slots_ || n > kBlockMax || n <= adpcm::kHeader || gen != want_.load(std::memory_order_relaxed) ||
      gen == stop_.load(std::memory_order_relaxed))
    return false;
  const uint32_t head = head_.load(std::memory_order_relaxed);
  if (head - tail_.load(std::memory_order_acquire) >= nSlots_) return false;
  Slot& s = slots_[head % nSlots_];
  s.gen = gen;
  s.rate = rate_;
  s.n = uint16_t(n);
  std::memcpy(s.d, block, n);
  head_.store(head + 1, std::memory_order_release);
  return true;
}

void Stream::go(uint32_t gen) { go_.store(gen, std::memory_order_release); }
void Stream::end(uint32_t gen) { end_.store(gen, std::memory_order_release); }

void Stream::stop(uint32_t gen) { stop_.store(gen, std::memory_order_release); }

bool Stream::finished(Played& p) {
  const uint32_t seq = doneSeq_.load(std::memory_order_acquire);
  if (seq == seen_) return false;
  seen_ = seq;
  p = done_;
  return true;
}

// ---- The sound task's side --------------------------------------------------

void Stream::finish(bool cut) {
  done_.gen = cur_;
  done_.underruns = underruns_;
  done_.ms = uint32_t(uint64_t(played_) * 1000 / kOutRate);
  done_.cut = cut;
  doneSeq_.fetch_add(1, std::memory_order_release);
  state_ = kIdle;
  loud_.store(false, std::memory_order_relaxed);
}

void Stream::fadeOut() {
  fadeFrom_ = last_;
  fade_ = fadeFrom_ ? kFade : 0;
  env_ = 0;
}

void Stream::giveWay() {
  if (state_ == kIdle) return;
  if (state_ != kWaiting) fadeOut();
  finish(true);
}

uint32_t Stream::resumeBlocks() const {
  const uint32_t per = blockSamples_ ? blockSamples_ : 641;
  const uint32_t rate = step_ ? uint32_t(uint64_t(step_) * kOutRate >> 16) : 16000;
  return (rate * kResumeMs / 1000 + per - 1) / per;
}

bool Stream::popBlock() {
  for (;;) {
    const uint32_t tail = tail_.load(std::memory_order_relaxed);
    if (tail == head_.load(std::memory_order_acquire)) return false;
    const Slot& s = slots_[tail % nSlots_];
    if (s.gen > cur_) return false;  // a newer stream's: it waits for want_ to move on
    uint32_t got = 0;
    if (s.gen == cur_) got = adpcm::decode(s.d, s.n, pcm_), step_ = uint32_t((uint64_t(s.rate) << 16) / kOutRate);
    tail_.store(tail + 1, std::memory_order_release);
    if (!got) continue;  // an older stream's, or not a block
    pcmN_ = got, pcmAt_ = 0;
    if (!blockSamples_) blockSamples_ = got;
    return true;
  }
}

bool Stream::nextSample(int& s) {
  if (pcmAt_ >= pcmN_ && !popBlock()) return false;
  s = pcm_[pcmAt_++];
  return true;
}

bool Stream::mix(uint8_t* out, size_t n) {
  if (!slots_) return false;
  const uint32_t want = want_.load(std::memory_order_acquire);
  if (want != cur_) {
    if (state_ != kIdle) {
      if (state_ != kWaiting) fadeOut();
      finish(true);
    }
    cur_ = want;
    state_ = kWaiting;
    pcmN_ = pcmAt_ = blockSamples_ = 0;
    a_ = b_ = 0, frac_ = 0, env_ = 0;
    underruns_ = played_ = 0;
  }
  if (state_ != kIdle && stop_.load(std::memory_order_acquire) == cur_) {
    if (state_ != kWaiting) fadeOut();
    finish(true);
  }
  // Blocks of a stream that's gone are dropped as they're reached.
  if (state_ == kIdle) {
    while (popBlock()) pcmAt_ = pcmN_;
  }
  const bool ended = end_.load(std::memory_order_acquire) == cur_;
  if (state_ == kWaiting && go_.load(std::memory_order_acquire) == cur_) {
    // Its rate comes with its first block.
    if (popBlock()) {
      state_ = kPlaying;
      started_ = true;
      b_ = pcm_[pcmAt_++];
    } else if (ended) {
      finish(false);  // nothing came
    }
  }
  if (state_ == kPaused) {
    const uint32_t buffered = head_.load(std::memory_order_acquire) - tail_.load(std::memory_order_relaxed);
    if (ended || buffered >= resumeBlocks()) state_ = kPlaying;
  }
  const int gain = vol_.load(std::memory_order_relaxed) * 256 / 10;
  int peak = 0;
  bool sounded = state_ == kPlaying;
  for (size_t j = 0; j < n; ++j) {
    int v = 0;
    if (state_ == kPlaying) {
      const int s = a_ + int((int64_t(b_ - a_) * frac_) >> 16);
      peak = s > peak ? s : -s > peak ? -s : peak;
      if (env_ < 256) env_ = env_ + kEnvStep > 256 ? 256 : env_ + kEnvStep;
      v = int((int64_t(s) * gain >> 8) * env_ >> 16);
      ++played_;
      frac_ += step_;
      while (frac_ >= 65536) {
        frac_ -= 65536;
        a_ = b_;
        if (nextSample(b_)) continue;
        last_ = v;
        fadeOut();
        if (end_.load(std::memory_order_acquire) == cur_) {
          finish(false);
        } else {
          ++underruns_;
          state_ = kPaused;
        }
        break;
      }
      last_ = v;
    }
    if (fade_) v += fadeFrom_ * int(fade_--) / int(kFade);
    int o = int(out[j]) + v;
    out[j] = uint8_t(o < 0 ? 0 : o > 255 ? 255 : o);
  }
  loud_.store(state_ == kPlaying && peak > kLoud, std::memory_order_relaxed);
  return sounded;
}

}  // namespace voice
