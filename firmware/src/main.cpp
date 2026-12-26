// Board entry point: the face, then bring up the screen and Bluetooth, then
// run Boop on LinkKit with USB serial and BLE as its links.
#include <Arduino.h>
#include <esp_heap_caps.h>

#include "app/device.h"
#include "board/audio.h"
#include "board/board_hal.h"
#include "board/display.h"
#include "linkkit/ble.h"
#include "linkkit/kit.h"
#include "linkkit/line_reader.h"
#ifdef BOOP_GEL_PROFILE
#include "render/profile.h"
#endif

namespace {

struct SerialOut : linkkit::Out {
  void write(const char* s, size_t n) override { Serial.write(reinterpret_cast<const uint8_t*>(s), n); }
};

board::BoardHal hal;
SerialOut usbOut;
linkkit::LineReader usbLine;
linkkit::Ble ble;
app::Device* device = nullptr;
linkkit::Kit* kit = nullptr;

// Messages are handled for at most this long before the next frame is drawn.
constexpr uint32_t kLinesUs = 8000;
// A line's bytes come together. One that stops partway for this long lost
// its end (the USB buffer was full and dropped it), and is dropped, so it
// can't swallow the next whole line, such as a stream's open.
constexpr uint32_t kCutLineMs = 500;
uint32_t usbCutSince = 0;  // when the USB buffer was seen empty partway through a line; 0 when not
#ifdef BOOP_GEL_PROFILE
// The board's frame timings, printed once a second with the face's own.
// Diagnostic text, not link JSON: a profiling build only.
// A sample is about 800 bytes, past the 256 the USB core queues by
// default, so this build gives it room for two (setup).
constexpr size_t kProfileTxBytes = 2048;
uint32_t profileAt = 0, profileFrames = 0, profileDraw = 0, profilePush = 0, profileWait = 0, profilePixels = 0;

// Every frame since the last sample, in tenths of a ms: from the one before
// it (what the eye sees) and its drawing. A mean hides a single late one.
constexpr int kProfileFrames = 64;
uint16_t frameGaps[kProfileFrames], frameDraws[kProfileFrames];
int frameCount = 0;
uint32_t frameAt = 0;

void noteProfileFrame(uint32_t at, uint32_t draw) {
  if (frameAt && frameCount < kProfileFrames) {
    frameGaps[frameCount] = uint16_t(min<uint32_t>((at - frameAt) / 100, 9999));
    frameDraws[frameCount++] = uint16_t(min<uint32_t>(draw / 100, 9999));
  }
  frameAt = at;
}

// Its line: `gel_frames` then gap/draw for each, in order.
void printFrames() {
  static char line[kProfileFrames * 10 + 16];
  int n = snprintf(line, sizeof(line), "gel_frames");
  for (int i = 0; i < frameCount; ++i)
    n += snprintf(line + n, sizeof(line) - size_t(n), " %u/%u", frameGaps[i], frameDraws[i]);
  frameCount = 0;
  line[n++] = '\n';
  if (Serial.availableForWrite() >= n) Serial.write(reinterpret_cast<const uint8_t*>(line), size_t(n));
}

void printProfile(uint32_t span) {
  char sample[640];
  int n = snprintf(sample, sizeof(sample),
                   "gel_profile fps_milli=%lu draw_us=%lu push_us=%lu wait_us=%lu push_px=%lu internal_free=%u "
                   "internal_min=%u psram_free=%u audio_write_errors=%lu cpu_mhz=%u",
                   (unsigned long)(profileFrames * 1000000u / span), (unsigned long)(profileDraw / profileFrames),
                   (unsigned long)(profilePush / profileFrames), (unsigned long)(profileWait / profileFrames),
                   (unsigned long)(profilePixels / profileFrames),
                   unsigned(heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT)),
                   unsigned(heap_caps_get_minimum_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT)),
                   unsigned(heap_caps_get_free_size(MALLOC_CAP_SPIRAM)), (unsigned long)hal.audioOut().errors,
                   unsigned(getCpuFrequencyMhz()));
  // Each latency's p95 and max (dbg.latency), then the face's own line.
  if (n > 0 && size_t(n) < sizeof(sample)) n += device->latencyFields(sample + n, sizeof(sample) - size_t(n));
  if (n > 0 && size_t(n) + 1 < sizeof(sample)) sample[n++] = '\n', sample[n] = 0;
  if (n > 0 && size_t(n) < sizeof(sample)) n += device->profile(sample + n, sizeof(sample) - size_t(n), profileFrames);
  // Profiling must never wait for a terminal to drain the USB queue.
  if (n > 0 && size_t(n) < sizeof(sample) && Serial.availableForWrite() >= n)
    Serial.write(reinterpret_cast<const uint8_t*>(sample), size_t(n));
}
#endif

}  // namespace

void setup() {
#ifdef BOOP_GEL_PROFILE
  render::profileClock = []() { return uint32_t(micros()); };
#endif
  // The face draws natively, into the panel's own surfaces (Device
  // allocates them); the 8-bit canvas comes only if dbg.pattern asks.
  auto face = render::makeFace();

  // Room for a burst: a picture's blob parts with the state and a request
  // behind them (about 2.2 KB) overflowed 2 KB and lost the last lines.
  Serial.setRxBufferSize(8192);
#ifdef BOOP_GEL_PROFILE
  Serial.setTxBufferSize(kProfileTxBytes);
#endif
  Serial.begin(460800);
  hal.begin();
  if (!face->drawsNative() || !board::displayBegin()) {
    // Nothing to draw with: say so on USB.
    for (;;) {
      Serial.println("{\"t\":\"dbg.fatal\",\"why\":\"no native face, or display init failed\"}");
      delay(2000);
    }
  }
  board::audioBegin();  // dbg.state audio.out.ready says whether it worked
  static app::Device dev(hal, nullptr, std::move(face));
  if (!dev.ready()) {
    for (;;) {
      Serial.println("{\"t\":\"dbg.fatal\",\"why\":\"native surface allocation failed\"}");
      delay(2000);
    }
  }
  static linkkit::Kit k(hal, dev, /*frozenClock=*/false);
  device = &dev;
  kit = &k;
  kit->setOut(linkkit::Link::kUsb, &usbOut);
  if (ble.begin(app::kBleNamePrefix, app::kIdPrefix)) kit->setOut(linkkit::Link::kBle, &ble);
  hal.setBle(&ble);
  // From here a loop that stops coming round for 5 s (the core's task
  // watchdog) restarts the board, and its next hello says `watchdog`.
  // Setup's slow start (the screen, the card) comes before it.
  enableLoopWDT();
}

void loop() {
  // Every message waiting, then one frame. Drawing between messages (up to 31 ms a
  // frame) let a burst overflow the receive buffers and lose messages. A
  // debug message ends the batch, since tests order it against ticks; each
  // reply still reflects every message before it.
  bool busy = false, debug = false;
  const uint32_t start = micros();
  for (bool more = true; more && !debug && micros() - start < kLinesUs;) {
    more = false;
    if (usbCutSince && Serial.available() > 0) {
      if (millis() - usbCutSince >= kCutLineMs) usbLine.clear();
      usbCutSince = 0;
    }
    while (Serial.available() > 0) {
      if (!usbLine.feed(char(Serial.read()))) continue;
      debug = kit->handleLine(usbLine.line(), usbLine.length(), linkkit::Link::kUsb);
      busy = more = true;
      break;
    }
    if (!debug && ble.poll(*kit)) busy = more = true;
  }
  if (!usbCutSince && usbLine.partial() && Serial.available() == 0) usbCutSince = millis() | 1;
  uint32_t t0 = micros();
  kit->tick();
  const bool drew = device->takeFrame();
  if (drew) {
    const uint32_t t1 = micros();
    uint32_t pushed = 0, waited = 0;
    if (auto* frames = device->frames()) {
      // A native frame is sent by the board's push task while the loop
      // draws the next: this waits only for the frame
      // before, if it's still going, and the push is the last one sent.
      board::displayPush(*frames);
      waited = micros() - t1;
      pushed = board::displayPushUs();
    }
    device->noteFrame(t1 - t0, pushed);
#ifdef BOOP_GEL_PROFILE
    ++profileFrames;
    profileDraw += t1 - t0;
    profilePush += pushed;
    profileWait += waited;
    if (auto* frames = device->frames()) profilePixels += frames->plan().pixels();
    noteProfileFrame(t1 + waited, t1 - t0);
    const uint32_t now = millis();
    if (now - profileAt >= 1000) {
      printProfile(now - profileAt);
      printFrames();
      profileAt = now;
      profileFrames = profileDraw = profilePush = profileWait = profilePixels = 0;
    }
#endif
  }
  // A native frame reaches the panel when the push task has sent it.
  for (uint32_t at; board::displayShown(at);) device->shown(at);
  // A quiet pass rests a moment, but not after a frame: the next is due.
  if (!busy && !drew) delay(1);
}
