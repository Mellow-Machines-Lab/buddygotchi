// The Mac's speech as it comes (voice/stream.h): IMA ADPCM blocks decoded
// as the Mac's encoder made them (the vectors are BoardSpeechTests'
// too), when it may start, its resampling to the output rate, an
// underrun's pause and going on, a stop's fade, a `say` it gives way to,
// the mouth, and how clean it sounds, measured.
#include <unity.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "speech.h"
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

std::vector<int16_t> mixFor(voice::Stream& s, size_t n) {
  std::vector<int16_t> out(n, 0);
  s.mix(out.data(), n);
  return out;
}

int biggestStep(const std::vector<int16_t>& v) {
  int m = 0;
  for (size_t i = 1; i < v.size(); ++i)
    m = std::abs(int(v[i]) - int(v[i - 1])) > m ? std::abs(int(v[i]) - int(v[i - 1])) : m;
  return m;
}

// A pitched-up voice, `t` seconds in, in 16-bit units: the same as
// BoardSpeechTests.speechLike, which made speech.h from it.
double voiceAt(double t) {
  const double pi = 3.14159265358979323846;
  const double phase = 300 * t - 100 / (2 * pi * 1.3) * std::cos(2 * pi * 1.3 * t);
  double s = 0;
  for (int k = 1; k <= 18; ++k) s += std::sin(2 * pi * k * phase + 0.7 * k * k) / k;
  return s * (0.55 + 0.45 * std::sin(2 * pi * 3 * t)) * 0.7 * 32767 / 3.5;
}

double db(double signal, double noise) { return 10 * std::log10(signal / noise); }

// The resampler's filter in double: a sinc cut at 90% of the source's
// limit, in a Blackman window 8.5 samples each side, its taps summing to 1.
double filtered(const std::vector<int16_t>& src, double at) {
  const double pi = 3.14159265358979323846;
  const int i = int(std::floor(at));
  double y = 0, sum = 0;
  for (int t = 0; t < voice::Stream::kTaps; ++t) {
    const double d = (t - (voice::Stream::kTaps / 2 - 1)) - (at - i), x = pi * 0.9 * d;
    const double h =
        (d == 0 ? 1 : std::sin(x) / x) * (0.42 + 0.5 * std::cos(pi * d / 8.5) + 0.08 * std::cos(2 * pi * d / 8.5));
    const int k = i - (voice::Stream::kTaps / 2 - 1) + t;
    y += h * (k >= 0 && k < int(src.size()) ? src[k] : 0);
    sum += h;
  }
  return y / sum;
}

struct Snr {
  double whole;  // against the voice itself
  double board;  // against what the codec gave, filtered in double: the board's own noise
};

// speech.h played at `vol`: the output's signal to noise at the time each
// output sample stands for, at the volume.
Snr playedSnr(int vol, const std::vector<int16_t>& decoded) {
  Rig r(64);
  r.s.volume(uint8_t(vol));
  const uint32_t gen = r.s.open(16000);
  for (size_t at = 0; at < sizeof kSpeech; at += kSpeechBlock) {
    const size_t n = sizeof kSpeech - at < kSpeechBlock ? sizeof kSpeech - at : kSpeechBlock;
    TEST_ASSERT_TRUE(r.s.push(gen, kSpeech + at, n));
  }
  r.s.go(gen);
  r.s.end(gen);
  std::vector<int16_t> out;
  voice::Stream::Played p;
  while (!r.s.finished(p)) {
    std::vector<int16_t> chunk = mixFor(r.s, 512);
    out.insert(out.end(), chunk.begin(), chunk.end());
  }
  // Output sample j stands for the source at j × step, less the half of
  // the resampler's taps it waits for.
  const uint64_t step = (uint64_t(16000) << 16) / voice::kOutRate;
  const double gain = vol * 256 / 10 / 256.0;
  double signal = 0, noise = 0, own = 0;
  for (size_t j = 1000; j + 1000 < out.size(); ++j) {
    const double at = double(j * step) / 65536 - voice::Stream::kTaps / 2;
    if (at >= kSpeechSamples - voice::Stream::kTaps) break;
    const double want = voiceAt(at / 16000) * gain, made = filtered(decoded, at) * gain;
    signal += want * want;
    noise += (out[j] - want) * (out[j] - want);
    own += (out[j] - made) * (out[j] - made);
  }
  return {db(signal, noise), db(signal, own)};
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
  std::vector<int16_t> out = mixFor(r.s, 512);
  TEST_ASSERT_TRUE(r.s.busy());
  for (int16_t v : out) TEST_ASSERT_EQUAL_INT16(0, v);  // not yet told it may go
  r.s.go(gen);
  r.s.end(gen);
  size_t sounded = 0;
  voice::Stream::Played p;
  bool loud = false;
  for (int k = 0; k < 40 && !r.s.finished(p); ++k) {
    out = mixFor(r.s, 512);
    loud = loud || r.s.loud();
    for (int16_t v : out) sounded += v != 0;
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
  std::vector<int16_t> all;
  for (int k = 0; k < 4; ++k) {
    std::vector<int16_t> out = mixFor(r.s, 512);
    all.insert(all.end(), out.begin(), out.end());
  }
  TEST_ASSERT_TRUE(r.s.busy());
  TEST_ASSERT_TRUE(biggestStep(all) < 40 * 256);  // no click as it ran dry
  TEST_ASSERT_EQUAL_INT16(0, all.back());
  // One block isn't enough to go on (150 ms is four); four are.
  r.s.push(gen, b.data(), b.size());
  std::vector<int16_t> out = mixFor(r.s, 512);
  for (int16_t v : out) TEST_ASSERT_EQUAL_INT16(0, v);
  for (int i = 0; i < 3; ++i) r.s.push(gen, b.data(), b.size());
  out = mixFor(r.s, 512);
  size_t sounded = 0;
  for (int16_t v : out) sounded += v != 0;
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
  std::vector<int16_t> out = mixFor(r.s, 512);
  TEST_ASSERT_TRUE(biggestStep(out) < 40 * 256);
  TEST_ASSERT_EQUAL_INT16(0, out.back());
  voice::Stream::Played p;
  TEST_ASSERT_TRUE(r.s.finished(p));
  TEST_ASSERT_TRUE(p.cut && p.gen == gen);
  // A newer one plays at once, past the older one's blocks.
  gen = r.s.open(16000);
  for (int i = 0; i < 4; ++i) r.s.push(gen, b.data(), b.size());
  r.s.go(gen);
  out = mixFor(r.s, 512);
  size_t sounded = 0;
  for (int16_t v : out) sounded += v != 0;
  TEST_ASSERT_TRUE(sounded > 400);
  TEST_ASSERT_TRUE(r.s.takeStarted());
  TEST_ASSERT_FALSE(r.s.takeStarted());
  // A `say` that starts: the stream gives way.
  r.s.giveWay();
  TEST_ASSERT_TRUE(r.s.finished(p));
  TEST_ASSERT_TRUE(p.cut && p.gen == gen);
  out = mixFor(r.s, 512);
  TEST_ASSERT_EQUAL_INT16(0, out.back());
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
  std::vector<int16_t> out = mixFor(r.s, 512);
  for (int16_t v : out) TEST_ASSERT_EQUAL_INT16(0, v);
  voice::Stream none;
  TEST_ASSERT_FALSE(none.ready());
  TEST_ASSERT_FALSE(none.push(none.open(16000), b.data(), b.size()));
}

// How clean the Mac's speech comes out of the board, measured on speech.h:
// the codec alone, then the whole way to the 16-bit output at volumes 2,
// 6 and 10, and the board's own part of the noise (the resampler's fixed
// point and the mix). The codec is what limits it (4-bit IMA ADPCM, about
// 26 dB on this bright voice); the board adds next to nothing (above 60 dB).
// The old 8-bit mix with linear interpolation measured 13.5, 20.9 and
// 22.9 dB the whole way, its own part 14 to 28 dB.
static void test_the_speech_comes_out_clean() {
  std::vector<int16_t> decoded;
  int16_t pcm[1 + 2 * (kSpeechBlock - voice::adpcm::kHeader)];
  for (size_t at = 0; at < sizeof kSpeech; at += kSpeechBlock) {
    const size_t n = sizeof kSpeech - at < kSpeechBlock ? sizeof kSpeech - at : kSpeechBlock;
    decoded.insert(decoded.end(), pcm, pcm + voice::adpcm::decode(kSpeech + at, n, pcm));
  }
  TEST_ASSERT_TRUE(decoded.size() >= kSpeechSamples);
  double signal = 0, noise = 0;
  for (uint32_t i = 0; i < kSpeechSamples; ++i) {
    const double want = std::round(voiceAt(double(i) / 16000));
    signal += want * want;
    noise += (decoded[i] - want) * (decoded[i] - want);
  }
  const double codec = db(signal, noise);
  char line[120];
  std::snprintf(line, sizeof line, "the codec alone: %.1f dB", codec);
  TEST_MESSAGE(line);
  TEST_ASSERT_TRUE(codec > 24);
  for (int vol : {2, 6, 10}) {
    const Snr played = playedSnr(vol, decoded);
    std::snprintf(line, sizeof line, "volume %d: %.1f dB the whole way, the board's own noise %.1f dB down", vol,
                  played.whole, played.board);
    TEST_MESSAGE(line);
    TEST_ASSERT_TRUE(played.whole > codec - 1);
    TEST_ASSERT_TRUE(played.board > (vol < 6 ? 55 : 60));
  }
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_the_codec_matches_the_macs);
  RUN_TEST(test_when_a_stream_may_start);
  RUN_TEST(test_a_stream_plays_its_blocks_and_finishes);
  RUN_TEST(test_an_underrun_pauses_and_goes_on);
  RUN_TEST(test_a_stream_is_cut_with_a_fade);
  RUN_TEST(test_volume_and_no_ring);
  RUN_TEST(test_the_speech_comes_out_clean);
  return UNITY_END();
}
