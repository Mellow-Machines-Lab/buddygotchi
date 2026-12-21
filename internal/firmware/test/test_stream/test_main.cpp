// The Mac's speech as it comes (voice/stream.h): IMA ADPCM blocks decoded
// as the Mac's encoder made them (the vectors are BoardSpeechTests'
// too), when it may start, its resampling to the output rate, an
// underrun's pause and going on, a stop's fade, a `say` it gives way to,
// and the mouth.
#include <unity.h>

#include <cstdlib>
#include <cstring>
#include <vector>

#include "voice/player.h"
#include "voice/stream.h"

void setUp() {}
void tearDown() {}

namespace {

// 50 samples of a sawtooth, in two blocks of at most 20 bytes, as the Mac
// encodes them (BoardSpeechTests.testTheCodecMatchesTheBoards).
const uint8_t kBlock1[] = {240, 216, 0, 0, 119, 119, 119, 231, 67, 51, 67, 243, 15, 1, 17, 241, 8, 16, 16, 241};
const int16_t kDecoded1[] = {-10000, -9989, -9959, -9896, -9760, -9467, -8836, -7479, -10001, -7597, -4786,
                             -2140,  264,   2449,  5005,  7409,  2725,  -7320, -5885, -1970,  -784,  2451,
                             5392,   8066,  -4091, -5828, -4249, -2814, 1101,  2287,  5522,   8463,  -4909};
const uint8_t kBlock2[] = {180, 226, 80, 0, 0, 1, 1, 15, 0, 16, 0, 15};
const int16_t kDecoded2[] = {-7500, -5589, -3852, 885,  2320, 6235, 7421,   -8759, -6447,
                             -4345, -2434, -697,  4040, 5475, 6780, -11018, -8475};

// A ring of its own for each test.
struct Rig {
  std::vector<uint8_t> mem;
  voice::Stream s;
  explicit Rig(uint32_t slots = 64) : mem(voice::Stream::bytesFor(slots)) { s.attach(mem.data(), slots); }
};

// A block of a loud steady level: its header's sample, and codes that
// don't move it, so any jump in the output is the stream's own doing.
std::vector<uint8_t> loudBlock() {
  std::vector<uint8_t> b(324, 0);
  b[0] = 0x00, b[1] = 0x20;  // 8192
  return b;
}

std::vector<uint8_t> mixFor(voice::Stream& s, size_t n) {
  std::vector<uint8_t> out(n, 128);
  s.mix(out.data(), n);
  return out;
}

int biggestStep(const std::vector<uint8_t>& v) {
  int m = 0;
  for (size_t i = 1; i < v.size(); ++i)
    m = std::abs(int(v[i]) - int(v[i - 1])) > m ? std::abs(int(v[i]) - int(v[i - 1])) : m;
  return m;
}

}  // namespace

static void test_the_codec_matches_the_macs() {
  int16_t out[64];
  TEST_ASSERT_EQUAL_UINT32(33, voice::adpcm::blockSamples(sizeof kBlock1));
  TEST_ASSERT_EQUAL_UINT32(33, voice::adpcm::decode(kBlock1, sizeof kBlock1, out));
  TEST_ASSERT_EQUAL_INT16_ARRAY(kDecoded1, out, 33);
  TEST_ASSERT_EQUAL_UINT32(17, voice::adpcm::decode(kBlock2, sizeof kBlock2, out));
  TEST_ASSERT_EQUAL_INT16_ARRAY(kDecoded2, out, 17);
  const uint8_t bad[] = {0, 0, 89, 0, 0};  // a step index past the table
  TEST_ASSERT_EQUAL_UINT32(0, voice::adpcm::decode(bad, sizeof bad, out));
  TEST_ASSERT_EQUAL_UINT32(0, voice::adpcm::decode(kBlock1, 3, out));
}

// It starts once its end has come, or 300 ms of it has and the rest will
// come in time at the pace it's coming.
static void test_when_a_stream_may_start() {
  using S = voice::Stream;
  const uint32_t bps = 8000;
  TEST_ASSERT_TRUE(S::mayStart(100, 0, 50, bps, true));           // its end
  TEST_ASSERT_FALSE(S::mayStart(2000, 0, 50, bps, false));        // under 300 ms of it
  TEST_ASSERT_TRUE(S::mayStart(2400, 0, 50, bps, false));         // its size unknown: the preroll alone
  TEST_ASSERT_TRUE(S::mayStart(2400, 40000, 100, bps, false));    // coming at 24 kB/s: plenty
  TEST_ASSERT_FALSE(S::mayStart(2400, 40000, 600, bps, false));   // at 4 kB/s, half its pace: wait
  TEST_ASSERT_TRUE(S::mayStart(24000, 40000, 6000, bps, false));  // at 4 kB/s with 3 s here: the rest in 4 s of 5
  TEST_ASSERT_TRUE(S::mayStart(40000, 40000, 6000, bps, false));  // all of it
}

// Waiting until it may go; then the blocks play resampled to 22.05 kHz,
// and the end finishes it, with no underrun.
static void test_a_stream_plays_its_blocks_and_finishes() {
  Rig r;
  r.s.volume(10);
  const uint32_t gen = r.s.open(16000);
  const std::vector<uint8_t> b = loudBlock();
  for (int i = 0; i < 4; ++i) TEST_ASSERT_TRUE(r.s.push(gen, b.data(), b.size()));
  std::vector<uint8_t> out = mixFor(r.s, 512);
  TEST_ASSERT_TRUE(r.s.busy());
  for (uint8_t v : out) TEST_ASSERT_EQUAL_UINT8(128, v);  // not yet told it may go
  r.s.go(gen);
  r.s.end(gen);
  size_t sounded = 0;
  voice::Stream::Played p;
  bool loud = false;
  for (int k = 0; k < 40 && !r.s.finished(p); ++k) {
    out = mixFor(r.s, 512);
    loud = loud || r.s.loud();
    for (uint8_t v : out) sounded += v != 128;
  }
  TEST_ASSERT_EQUAL_UINT32(gen, p.gen);
  TEST_ASSERT_FALSE(p.cut);
  TEST_ASSERT_EQUAL_UINT32(0, p.underruns);
  // 4 × 641 samples at 16 kHz is 160 ms, 3533 samples at 22.05 kHz.
  TEST_ASSERT_UINT32_WITHIN(20, 160, p.ms);
  TEST_ASSERT_TRUE(sounded > 3000);
  TEST_ASSERT_TRUE(loud);
  TEST_ASSERT_FALSE(r.s.busy());
  TEST_ASSERT_FALSE(r.s.loud());
}

// Run dry before its end: it fades to silence, counts an underrun, and goes
// on once enough has come again.
static void test_an_underrun_pauses_and_goes_on() {
  Rig r;
  r.s.volume(10);
  const uint32_t gen = r.s.open(16000);
  const std::vector<uint8_t> b = loudBlock();
  r.s.push(gen, b.data(), b.size());
  r.s.go(gen);
  std::vector<uint8_t> all;
  for (int k = 0; k < 4; ++k) {
    std::vector<uint8_t> out = mixFor(r.s, 512);
    all.insert(all.end(), out.begin(), out.end());
  }
  TEST_ASSERT_TRUE(r.s.busy());
  TEST_ASSERT_TRUE(biggestStep(all) < 40);  // no click as it ran dry
  TEST_ASSERT_EQUAL_UINT8(128, all.back());
  // One block isn't enough to go on (150 ms is four); four are.
  r.s.push(gen, b.data(), b.size());
  std::vector<uint8_t> out = mixFor(r.s, 512);
  for (uint8_t v : out) TEST_ASSERT_EQUAL_UINT8(128, v);
  for (int i = 0; i < 3; ++i) r.s.push(gen, b.data(), b.size());
  out = mixFor(r.s, 512);
  size_t sounded = 0;
  for (uint8_t v : out) sounded += v != 128;
  TEST_ASSERT_TRUE(sounded > 400);
  r.s.end(gen);
  voice::Stream::Played p;
  for (int k = 0; k < 40 && !r.s.finished(p); ++k) mixFor(r.s, 512);
  TEST_ASSERT_EQUAL_UINT32(1, p.underruns);
  TEST_ASSERT_FALSE(p.cut);
}

// A stop, a newer stream or a `say` cuts it with a fade; what's left of it
// in the ring never plays; a full ring refuses blocks.
static void test_a_stream_is_cut_with_a_fade() {
  Rig r(8);
  r.s.volume(10);
  uint32_t gen = r.s.open(16000);
  const std::vector<uint8_t> b = loudBlock();
  for (int i = 0; i < 8; ++i) TEST_ASSERT_TRUE(r.s.push(gen, b.data(), b.size()));
  TEST_ASSERT_FALSE(r.s.push(gen, b.data(), b.size()));  // full
  r.s.go(gen);
  mixFor(r.s, 300);
  r.s.stop(gen);
  TEST_ASSERT_FALSE(r.s.push(gen, b.data(), b.size()));  // stopped: refused
  std::vector<uint8_t> out = mixFor(r.s, 512);
  TEST_ASSERT_TRUE(biggestStep(out) < 40);
  TEST_ASSERT_EQUAL_UINT8(128, out.back());
  voice::Stream::Played p;
  TEST_ASSERT_TRUE(r.s.finished(p));
  TEST_ASSERT_TRUE(p.cut && p.gen == gen);
  // A newer one plays at once, past the older one's blocks.
  gen = r.s.open(16000);
  for (int i = 0; i < 4; ++i) r.s.push(gen, b.data(), b.size());
  r.s.go(gen);
  out = mixFor(r.s, 512);
  size_t sounded = 0;
  for (uint8_t v : out) sounded += v != 128;
  TEST_ASSERT_TRUE(sounded > 400);
  TEST_ASSERT_TRUE(r.s.takeStarted());
  TEST_ASSERT_FALSE(r.s.takeStarted());
  // A `say` that starts: the stream gives way.
  r.s.giveWay();
  TEST_ASSERT_TRUE(r.s.finished(p));
  TEST_ASSERT_TRUE(p.cut && p.gen == gen);
  out = mixFor(r.s, 512);
  TEST_ASSERT_EQUAL_UINT8(128, out.back());
  TEST_ASSERT_FALSE(r.s.busy());
}

// Volume 0 is silence; no ring, no streams.
static void test_volume_and_no_ring() {
  Rig r;
  r.s.volume(0);
  const uint32_t gen = r.s.open(16000);
  const std::vector<uint8_t> b = loudBlock();
  for (int i = 0; i < 4; ++i) r.s.push(gen, b.data(), b.size());
  r.s.go(gen);
  std::vector<uint8_t> out = mixFor(r.s, 512);
  for (uint8_t v : out) TEST_ASSERT_EQUAL_UINT8(128, v);
  voice::Stream none;
  TEST_ASSERT_FALSE(none.ready());
  TEST_ASSERT_FALSE(none.push(none.open(16000), b.data(), b.size()));
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_the_codec_matches_the_macs);
  RUN_TEST(test_when_a_stream_may_start);
  RUN_TEST(test_a_stream_plays_its_blocks_and_finishes);
  RUN_TEST(test_an_underrun_pauses_and_goes_on);
  RUN_TEST(test_a_stream_is_cut_with_a_fade);
  RUN_TEST(test_volume_and_no_ring);
  return UNITY_END();
}
