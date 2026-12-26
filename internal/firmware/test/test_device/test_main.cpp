// Boop on LinkKit, message in and message out: its vocabulary,
// its rules for the queue, the debug channel and inputs, through the same
// Hal the simulator uses.
#include <unity.h>

#include "voice_file.h"  // internal/firmware/
#include "stub_face.h"  // internal/firmware/
#include "wrapped_face.h"  // internal/firmware/

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <memory>
#include <cstring>
#include <string>
#include <utility>
#include <vector>

#include "app/device.h"
#include "app/touch_map.h"
#include "linkkit/codec.h"
#include "linkkit/kit.h"
#include "linkkit/line_reader.h"
#include "render/palette.h"
#include "render/show.h"

void setUp() {}
void tearDown() {}

namespace {

struct FakeHal : app::Hal {
  uint32_t real = 0;
  bool boot = false;
  uint8_t bl = 255;
  uint32_t realMs() override { return real; }
  void setBacklight(uint8_t level) override { bl = level; }
  bool bootDown() override { return boot; }
  const char* fwVersion() override { return "t"; }
  const char* gitSha() override { return "abc"; }
  std::vector<voice::Say> said;
  int hushes = 0;
  void say(const voice::Say& l) override { said.push_back(l); }
  void hush() override { ++hushes; }
  std::vector<voice::Effect> effects;
  int effectStops = 0;
  void effect(const voice::Effect& e) override { effects.push_back(e); }
  void stopEffects() override { ++effectStops; }
  bool touching = false;  // the panel, at the middle of the face, or where a test puts it
  int touchX = 160, touchY = 100;
  bool touch(int& x, int& y) override {
    if (touching) x = touchX, y = touchY;
    return touching;
  }
  bool lifted = false;  // the panel says the finger lifted, once
  bool touchLifted() override { return std::exchange(lifted, false); }
  bool packOk = false;  // dbg.card's `end` swaps a voice file in
  bool copyEnd(uint32_t, uint32_t, const char*& why) override { return why = "no card", packOk; }
  voice::Stream* speech = nullptr;  // the board's ring for the Mac's speech; none in the simulator
  voice::Stream* stream() override { return speech; }
};

struct Capture : linkkit::Out {
  std::string text;
  void write(const char* s, size_t n) override { text.append(s, n); }
};

struct Rig {
  FakeHal hal;
  Capture usb, ble;
  std::vector<uint8_t> px = std::vector<uint8_t>(size_t(render::kWidth) * render::kHeight);
  app::Device dev{hal, px.data(), std::make_unique<testface::StubFace>()};
  linkkit::Kit kit{hal, dev, true};
  Rig() {
    kit.setOut(linkkit::Link::kUsb, &usb);
    kit.setOut(linkkit::Link::kBle, &ble);
    kit.tick();
  }
  void usbLine(const char* s) {
    kit.handleLine(s, std::strlen(s), linkkit::Link::kUsb);
    kit.tick();
  }
  void bleLine(const char* s) { kit.handleLine(s, std::strlen(s), linkkit::Link::kBle); }
  // A pixel of the frame the board would push.
  uint8_t at(int x, int y) const { return px[size_t(y) * render::kWidth + x]; }
  // What's on the screen, as dbg.state says.
  std::string screen() {
    usbLine("{\"t\":\"dbg.state\"}");
    size_t i = usb.text.rfind("\"screen\":\"") + 10;
    return usb.text.substr(i, usb.text.find('"', i) - i);
  }
};

bool has(const std::string& s, const char* needle) { return s.find(needle) != std::string::npos; }
bool has(const std::string& s, const std::string& needle) { return s.find(needle) != std::string::npos; }

// Runs the frozen clock from `from` to `to` in 10 ms steps, ticking each.
void runClock(Rig& r, uint32_t from, uint32_t to) {
  for (uint32_t t = from; t <= to; t += 10) {
    char step[64];
    std::snprintf(step, sizeof(step), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(t));
    r.usbLine(step);
  }
}

bool played(const FakeHal& h, const char* clip) {
  for (const voice::Effect& e : h.effects)
    if (e.clip == testface::clips().index(clip)) return true;
  return false;
}

}  // namespace

// The Mac's speech (linkkit's stream, channel "voice"): a board with a ring
// names it in hello and takes IMA ADPCM; the simulator names none. Its
// blocks reach the ring, it may go once enough has come, and once the
// sound has played it the kit reports it with the sound's figures.
static void test_the_macs_speech_plays_as_it_comes() {
  {
    Rig plain;
    plain.usbLine("{\"t\":\"state\"}");
    TEST_ASSERT_FALSE(has(plain.usb.text, "\"streams\""));
  }
  FakeHal hal;
  std::vector<uint8_t> ring(voice::Stream::bytesFor(32));
  voice::Stream speech;
  speech.attach(ring.data(), 32);
  hal.speech = &speech;
  std::vector<uint8_t> px(size_t(render::kWidth) * render::kHeight);
  app::Device dev{hal, px.data(), std::make_unique<testface::StubFace>()};
  linkkit::Kit kit{hal, dev, true};
  Capture usb;
  kit.setOut(linkkit::Link::kUsb, &usb);
  auto line = [&](const std::string& s) {
    kit.handleLine(s.c_str(), s.size(), linkkit::Link::kUsb);
    kit.tick();
  };
  line("{\"t\":\"state\",\"vol\":10}");
  TEST_ASSERT_TRUE(has(usb.text, "\"streams\":[\"voice\"]"));
  // Another format, or none: refused.
  line("{\"t\":\"stream\",\"id\":3,\"n\":0,\"ch\":\"voice\",\"info\":{\"fmt\":\"mp3\",\"rate\":16000,\"block\":324}}");
  TEST_ASSERT_TRUE(has(usb.text, "{\"id\":3,\"how\":\"refused\"}"));
  // Two blocks of a steady level, all of it said in its size.
  std::string block(324, '\0');
  block[1] = 0x20;
  char b64[512];
  struct Sink {
    static void put(void* ctx, const char* t, size_t n) { static_cast<std::string*>(ctx)->append(t, n); }
  };
  std::string text;
  linkkit::Base64Writer w(&Sink::put, &text);
  w.write(reinterpret_cast<const uint8_t*>(block.data()), block.size());
  w.finish();
  std::snprintf(b64, sizeof b64, "%s", text.c_str());
  line("{\"t\":\"stream\",\"id\":4,\"n\":0,\"ch\":\"voice\",\"size\":648,"
       "\"info\":{\"fmt\":\"ima_adpcm\",\"rate\":16000,\"block\":324}}");
  line(std::string("{\"t\":\"stream\",\"id\":4,\"n\":1,\"d\":\"") + b64 + "\"}");
  line(std::string("{\"t\":\"stream\",\"id\":4,\"n\":2,\"d\":\"") + b64 + "\"}");
  line("{\"t\":\"stream\",\"id\":4,\"n\":3,\"end\":true}");
  TEST_ASSERT_FALSE(has(usb.text, "\"id\":4,\"how\""));  // not played yet
  // The sound's task plays it.
  std::vector<int16_t> out(512, 0);
  size_t sounded = 0;
  for (int k = 0; k < 8; ++k) {
    std::fill(out.begin(), out.end(), 0);
    speech.mix(out.data(), out.size());
    for (int16_t v : out) sounded += v != 0;
    kit.tick();
  }
  TEST_ASSERT_TRUE(sounded > 1500);
  TEST_ASSERT_TRUE(has(usb.text, "{\"t\":\"ev\",\"kind\":\"stream\",\"data\":{\"id\":4,\"how\":\"end\",\"bytes\":648,"
                                 "\"parts\":2,\"lost\":0,"));
  TEST_ASSERT_TRUE(has(usb.text, "\"underruns\":0,\"played_ms\":"));
  // One cut midway is reported at once.
  line("{\"t\":\"stream\",\"id\":5,\"n\":0,\"ch\":\"voice\",\"info\":{\"fmt\":\"ima_adpcm\",\"rate\":16000,\"block\":324}}");
  line(std::string("{\"t\":\"stream\",\"id\":5,\"n\":1,\"d\":\"") + b64 + "\"}");
  line("{\"t\":\"stream\",\"id\":5,\"cut\":true}");
  TEST_ASSERT_TRUE(has(usb.text, "\"id\":5,\"how\":\"cut\",\"bytes\":324"));
  // One whose end is lost (R2D-1) doesn't wait for a newer stream: after
  // kStreamQuietMs with nothing coming it ends, plays what came and is
  // reported.
  line("{\"t\":\"stream\",\"id\":6,\"n\":0,\"ch\":\"voice\",\"info\":{\"fmt\":\"ima_adpcm\",\"rate\":16000,\"block\":324}}");
  line(std::string("{\"t\":\"stream\",\"id\":6,\"n\":1,\"d\":\"") + b64 + "\"}");
  hal.real += linkkit::kStreamQuietMs - 10;
  kit.tick();
  TEST_ASSERT_FALSE(has(usb.text, "\"id\":6,\"how\""));
  hal.real += 10;
  kit.tick();
  for (int k = 0; k < 8; ++k) speech.mix(out.data(), out.size()), kit.tick();
  TEST_ASSERT_TRUE(has(usb.text, "\"id\":6,\"how\":\"end\",\"bytes\":324,\"parts\":1,\"lost\":0,"));
}

static void test_ping_reports_version_and_link() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.ping\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"sha\":\"abc\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"link\":\"none\""));  // dbg.* doesn't count as the Mac
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.ping\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"link\":\"usb\""));
}

// Pins the AMOLED's touch map: a finger on the panel lands on the canvas
// pixel the face drew there. The gel draws canvas (x, y) at surface
// (x · 502 / 320, y · 410 / 240), and the surface is turned onto the
// 410 × 502 panel its top on the left: panel (sy, 501 - sx).
static void test_the_touch_map_is_the_whole_panels() {
  for (const bool left : {true, false}) {
    const int points[][2] = {{0, 0}, {319, 239}, {160, 120}, {20, 200}, {300, 30}};
    for (const auto& p : points) {
      const int sx = p[0] * 502 / 320, sy = p[1] * 410 / 240;
      const int rx = left ? sy : 409 - sy, ry = left ? 501 - sx : sx;
      int x, y;
      app::canvasPixelAt(rx, ry, 410, 502, left, x, y);
      TEST_ASSERT_INT_WITHIN(1, p[0], x);
      TEST_ASSERT_INT_WITHIN(1, p[1], y);
    }
    int x, y;
    app::canvasPixelAt(5000, -5000, 410, 502, left, x, y);  // off the panel: kept on the canvas
    TEST_ASSERT_EQUAL(left ? 319 : 0, x);
    TEST_ASSERT_EQUAL(left ? 239 : 0, y);
  }
}

static void test_debug_is_ignored_over_ble() {
  Rig r;
  r.kit.handleLine("{\"t\":\"dbg.ping\"}", 16, linkkit::Link::kBle);
  TEST_ASSERT_TRUE(r.ble.text.empty());
}

static int count(const std::string& s, const char* needle) {
  int n = 0;
  for (size_t at = s.find(needle); at != std::string::npos; at = s.find(needle, at + 1)) ++n;
  return n;
}

// linkkit/SPEC.md §3, §5: Boop's hello, sent in answer
// to the Mac's first message on a link, not at connect, then every 60 s on
// the Mac's link. It names the voice file on its card and the character
// pack it was built with, which the Mac checks, why it last restarted,
// and fits in 512 bytes.
static void test_hello_on_the_first_message_and_every_minute() {
  Rig r;
  r.hal.real = 1000;
  r.kit.connected();
  TEST_ASSERT_FALSE(has(r.ble.text, "\"hello\""));  // nothing at connect
  r.bleLine("{\"t\":\"state\",\"base\":\"idle\"}");
  std::string hello =
      std::string(
          "{\"t\":\"hello\",\"kit\":1,\"app\":\"boop\",\"id\":\"b00p-0000\",\"fw\":\"t\",\"does\":["
          "\"react\",\"task_complete\",\"reply_ready\","
          "\"wake_up\",\"listening\",\"stop_listening\",\"notice\",\"call\"],\"voice\":\"") +
      voice::assetsVersion() + "\",\"nudge\":2,\"face\":\"stub\",\"pack\":\"" + render::kPackId + " " + render::kPackVersion +
      "\",\"reset\":\"power\"}\n";
  TEST_ASSERT_EQUAL(12, int(std::strlen(voice::assetsVersion())));
  TEST_ASSERT_EQUAL_STRING(hello.c_str(), r.ble.text.c_str());
  TEST_ASSERT_TRUE(hello.size() - 1 <= linkkit::kMaxLine);
  TEST_ASSERT_EQUAL(int(hello.size() - 1), int(r.kit.helloLength()));  // so it goes whole
  r.hal.real = 60999;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(1, count(r.ble.text, "\"hello\""));
  r.hal.real = 61000;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(2, count(r.ble.text, "\"hello\""));
  // Input goes to the Mac on Bluetooth; nothing leaks onto USB.
  r.hal.boot = true;
  r.kit.tick();
  r.hal.boot = false;
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_TRUE(has(r.ble.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"poked\",\"data\":{\"src\":\"button\"}}\n"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"hello\""));
  r.kit.disconnected();
  r.hal.real = 200000;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(2, count(r.ble.text, "\"hello\""));
  r.usbLine("{\"t\":\"dbg.ping\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"link\":\"none\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"ble\":\"off\""));
}

// A new voice file on the card changes hello's `voice`,
// so hello goes again, on the Mac's link.
static void test_hello_again_when_the_voice_file_changes() {
  Rig r;
  r.hal.packOk = true;
  r.kit.connected();
  r.bleLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_EQUAL_INT(1, count(r.ble.text, "\"hello\""));
  r.usbLine("{\"t\":\"dbg.card\",\"op\":\"end\",\"size\":0,\"crc\":0}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"dbg.card\",\"op\":\"end\",\"ok\":true,"));
  TEST_ASSERT_EQUAL_INT(2, count(r.ble.text, "\"hello\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"hello\""));  // the tool isn't the Mac
}

// A real press goes to every live Mac link. A tool's
// do over USB while the app is on Bluetooth (boopctl takes) doesn't
// take the taps away from the app; USB gets a copy while
// the Mac spoke there in the last 30 s.
static void test_input_reaches_every_live_link() {
  Rig r;
  auto step = [&](int ms) {
    std::string s = "{\"t\":\"dbg.clock\",\"step\":" + std::to_string(ms) + "}";
    r.usbLine(s.c_str());
  };
  auto press = [&](int ms, int every) {  // BOOT, held for `ms`
    step(50);  // past BOOT's debounce
    r.hal.boot = true;
    r.kit.tick();
    for (int at = every; at <= ms; at += every) step(every);
    r.hal.boot = false;
    step(every);
  };
  const char* tap = "{\"t\":\"ev\",\"kind\":\"tap\",";  // with what it did
  const char* talkOn = "{\"t\":\"ev\",\"kind\":\"talk_on\",\"did\":\"listening\"}\n";
  const char* talkOff = "{\"t\":\"ev\",\"kind\":\"talk_off\"}\n";
  r.kit.connected();
  r.bleLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.hal.real = 1000;
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  press(100, 100);  // a tap
  press(800, 500);  // a hold: push-to-talk, and no tap
  for (const std::string* out : {&r.ble.text, &r.usb.text}) {
    TEST_ASSERT_EQUAL_INT(1, count(*out, tap));
    TEST_ASSERT_EQUAL_INT(1, count(*out, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"poked\",\"data\":{\"src\":\"button\"}}\n"));
    TEST_ASSERT_EQUAL_INT(1, count(*out, talkOn));
    TEST_ASSERT_EQUAL_INT(1, count(*out, talkOff));
  }
  // 30 s after the tool's last word, only Bluetooth hears.
  r.hal.real = 31000;
  press(100, 100);
  TEST_ASSERT_EQUAL_INT(2, count(r.ble.text, tap));
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, tap));
  // Listening still waits for the reply, so that tap only dipped the face.
  TEST_ASSERT_TRUE(has(r.ble.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"dip\",\"data\":{\"src\":\"button\"}}\n"));
  // Disconnected, Bluetooth hears nothing more.
  r.kit.disconnected();
  press(100, 100);
  TEST_ASSERT_EQUAL_INT(2, count(r.ble.text, tap));
}

// Input a tool injects (dbg.press, dbg.touch) goes back
// only over USB, where the tool is, even while the everyday app is on
// Bluetooth, so a test run never reaches the everyday app, or its mic: a
// held dbg.press is push-to-talk on USB alone.
static void test_injected_input_stays_on_usb() {
  Rig r;
  const char* tap = "{\"t\":\"ev\",\"kind\":\"tap\",";
  r.kit.connected();
  r.bleLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.reset\"}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":800}");
  for (int ms = 0; ms <= 900; ms += 10) r.usbLine("{\"t\":\"dbg.clock\",\"step\":10}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "{\"t\":\"ev\",\"kind\":\"talk_on\",\"did\":\"listening\"}\n"));
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "{\"t\":\"ev\",\"kind\":\"talk_off\"}\n"));
  r.usbLine("{\"t\":\"do\",\"name\":\"stop_listening\",\"play\":\"now\"}");  // the tool's reply
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":200}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, tap));
  TEST_ASSERT_FALSE(has(r.ble.text, "\"kind\":\"t"));  // no tap, talk_on or talk_off
  // With only dbg.* traffic from the tool, too.
  r.hal.real = 60000;
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":200}");
  TEST_ASSERT_EQUAL_INT(2, count(r.usb.text, tap));
  TEST_ASSERT_FALSE(has(r.ble.text, "\"kind\":\"t"));
}

// linkkit/SPEC.md §5: USB has no connect event: the Mac's first word, or
// its first after 30 s of silence, gets a hello; and so does the Mac's own
// hello, which it sends first on every connect, so a Mac relaunched within
// the 30 s hears one too.
static void test_usb_hello_when_the_mac_first_speaks() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.ping\"}");
  TEST_ASSERT_FALSE(has(r.usb.text, "\"hello\""));  // tools don't count
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "\"hello\""));
  r.hal.real = 20000;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "\"hello\""));
  r.hal.real = 50000;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_EQUAL_INT(2, count(r.usb.text, "\"hello\""));
  r.hal.real = 55000;  // the app relaunched: hello, then its state
  r.usbLine("{\"t\":\"hello\"}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_EQUAL_INT(3, count(r.usb.text, "{\"t\":\"hello\",\"kit\":1,\"app\":\"boop\","));
}

// Reconnecting: a Bluetooth link with no message from the
// Mac for 30 s is dropped, and if that didn't take, dropped again 30 s
// later. USB has no connection to let go, so only Bluetooth is checked.
static void test_a_quiet_link_is_dropped_after_30_s() {
  TEST_ASSERT_EQUAL_UINT32(30000, linkkit::kHostGoneMs);
  Rig r;
  TEST_ASSERT_FALSE(r.kit.shouldDrop());  // not connected
  r.hal.real = 1000;
  r.kit.connected();
  r.hal.real = 30999;
  TEST_ASSERT_FALSE(r.kit.shouldDrop());
  r.hal.real = 20000;
  r.bleLine("{\"t\":\"state\",\"base\":\"idle\"}");  // the Mac's 10 s keepalive
  r.hal.real = 49999;
  TEST_ASSERT_FALSE(r.kit.shouldDrop());
  r.hal.real = 50000;
  TEST_ASSERT_TRUE(r.kit.shouldDrop());
  r.hal.real = 50001;
  TEST_ASSERT_FALSE(r.kit.shouldDrop());
  r.hal.real = 80000;
  TEST_ASSERT_TRUE(r.kit.shouldDrop());
  r.kit.disconnected();
  r.hal.real = 200000;
  TEST_ASSERT_FALSE(r.kit.shouldDrop());
  r.hal.real = 0xFFFFF000u;  // millis() wraps
  r.kit.connected();
  r.hal.real = 0x00001000u;
  TEST_ASSERT_FALSE(r.kit.shouldDrop());
  r.hal.real = 0xFFFFF000u + 30000;
  TEST_ASSERT_TRUE(r.kit.shouldDrop());
}

static void test_pattern_until_next_state() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.pattern\"}");
  TEST_ASSERT_EQUAL_STRING("pattern", r.screen().c_str());
  TEST_ASSERT_TRUE(r.dev.takeFrame());
  r.usbLine("{\"t\":\"state\",\"base\":\"working\"}");
  TEST_ASSERT_EQUAL_STRING("face", r.screen().c_str());
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"working\""));
}

// `state` carries the mood, and like every field it's a
// snapshot: a state without one, or with one the device doesn't know, is
// happy again.
static void test_state_carries_the_mood() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"mood\":\"happy\""));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"determined\"}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"working\",\"act\":null,\"mood\":\"determined\""));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"sulky\"}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"mood\":\"happy\""));
  r.usbLine("{\"t\":\"state\",\"mood\":\"sad\"}");
  r.usbLine("{\"t\":\"state\",\"base\":\"napping\"}");  // a base it doesn't know is idle
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"idle\",\"act\":null,\"mood\":\"happy\""));
}

static void test_injected_tap_reaches_the_mac() {
  Rig r;
  r.usbLine("{\"t\":\"state\"}");  // the Mac is on USB
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"poked\",\"data\":{\"src\":\"button\"}}\n"));
}

// A tap while the brain's finish names whose turn it was
// only dips the face and carries that call's id, the thread the Mac
// opens; the finish plays on.
static void test_a_tap_on_a_named_finish_carries_its_id() {
  Rig r;
  r.usbLine("{\"t\":\"state\"}");
  r.usbLine("{\"t\":\"do\",\"id\":42,\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\","
            "\"who\":{\"agent\":\"claude\",\"thread\":\"fix-nav\"}}}");
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"dip\",\"data\":{\"src\":\"button\",\"on\":42}}\n"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"ended\""));  // not cut
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"anim\":\"task_complete\""));
}

// A touch on the face's middle is a boop on the nose, but on a named
// finish it's a tap on it, as anywhere else: it opens that thread, and
// the finish plays on.
static void test_the_nose_on_a_named_finish_is_a_tap() {
  Rig r;
  r.usbLine("{\"t\":\"state\"}");
  r.usbLine("{\"t\":\"do\",\"id\":42,\"name\":\"reply_ready\",\"play\":\"now\",\"args\":{"
            "\"who\":{\"agent\":\"claude\",\"thread\":\"fix-nav\"}}}");
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":134}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":200}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"dip\",\"data\":{\"src\":\"screen\",\"on\":42,\"was\":\"nose\"}}\n"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"gesture\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"ended\""));  // not cut
  // With no finish, the nose is a boop.
  r.usbLine("{\"t\":\"dbg.reset\"}");
  r.usbLine("{\"t\":\"state\"}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":134}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":200}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"kind\":\"gesture\",\"did\":\"nose\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
}

// A touch Boop felt in the Mac's window comes in the state, by its number:
// the board reacts to each once, and tells nobody. One there before the
// board first heard the Mac isn't new.
static void test_a_touch_felt_in_another_window_plays_here_once() {
  const auto felt = [](int n, const char* as) {
    return "{\"t\":\"state\",\"touch\":{\"n\":" + std::to_string(n) + ",\"as\":\"" + as + "\"}}";
  };
  const auto shows = [](Rig& r) {
    r.usb.text.clear();
    r.usbLine("{\"t\":\"dbg.state\"}");
    return r.usb.text;
  };
  Rig old;
  old.usbLine(felt(7, "tap").c_str());
  TEST_ASSERT_FALSE(has(shows(old), "\"poked\""));

  Rig r;
  r.usbLine("{\"t\":\"state\"}");
  r.usb.text.clear();
  r.usbLine(felt(1, "tap").c_str());
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  TEST_ASSERT_TRUE_MESSAGE(has(shows(r), "\"poked\""), r.usb.text.c_str());
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":8000}");
  r.usbLine(felt(1, "tap").c_str());  // the keepalive says it again
  TEST_ASSERT_FALSE(has(shows(r), "\"poked\""));
  r.usbLine(felt(2, "stroke").c_str());
  TEST_ASSERT_TRUE_MESSAGE(has(shows(r), "\"gesture\""), r.usb.text.c_str());
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"gesture\""));
}

// While a finish shows, a touch under 400 ms opens
// its thread, whatever the classifier calls it, a quick stroke on the body
// too; a slow stroke stays a stroke; away from a finish every one stays a
// gesture.
static void test_a_brief_touch_on_a_finish_is_a_tap() {
  TEST_ASSERT_EQUAL_UINT32(400, app::Device::kBriefOnFinishMs);
  const char* finish = "{\"t\":\"do\",\"id\":42,\"name\":\"reply_ready\",\"play\":\"now\",\"args\":{"
                       "\"who\":{\"agent\":\"claude\",\"thread\":\"fix-nav\"}}}";
  const auto tapWas = [](const char* was) {
    return std::string("{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"dip\",\"data\":{\"src\":\"screen\",\"on\":42,\"was\":\"") + was +
           "\"}}\n";
  };
  // A touch from (160, 60) down to (160, 200) over `ms`.
  const auto stroke = [](Rig& r, const char* first, uint32_t ms, uint32_t stepMs, uint32_t until) {
    r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
    r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
    if (first) r.usbLine(first);
    char line[96];
    std::snprintf(line, sizeof(line), "{\"t\":\"dbg.touch\",\"x\":160,\"y\":60,\"to_x\":160,\"to_y\":200,\"ms\":%u}",
                  unsigned(ms));
    r.usbLine(line);
    for (uint32_t t = 1000 + stepMs; t <= until; t += stepMs) {
      std::snprintf(line, sizeof(line), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(t));
      r.usbLine(line);
    }
  };
  // A finger wiggling in one spot for 200 ms, on the panel.
  const auto tickle = [](Rig& r, const char* first) {
    r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
    r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
    if (first) r.usbLine(first);
    r.hal.touchY = 60;
    for (uint32_t ms = 100; ms < 400; ms += 5) {
      r.hal.real = ms;
      r.hal.touching = ms < 300;
      r.hal.touchX = 150 + ((ms - 100) / 20 % 2) * 30;
      r.kit.tick();
    }
  };
  {  // A quick stroke.
    Rig r;
    stroke(r, finish, 160, 40, 1400);
    TEST_ASSERT_TRUE(has(r.usb.text, tapWas("stroke").c_str()));
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"gesture\""));
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"ended\""));  // the finish plays on
  }
  {  // A brief tickle.
    Rig r;
    tickle(r, finish);
    TEST_ASSERT_TRUE(has(r.usb.text, tapWas("tickle").c_str()));
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"gesture\""));
  }
  {  // A slow stroke stays a stroke, and opens nothing.
    Rig r;
    stroke(r, finish, 900, 100, 2000);
    TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"stroke\"}\n"));
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  }
  {  // Away from a finish, they're gestures.
    Rig swipe, wiggle;
    stroke(swipe, nullptr, 160, 40, 1400);
    TEST_ASSERT_TRUE(has(swipe.usb.text, "\"kind\":\"gesture\",\"did\":\"stroke\""));
    TEST_ASSERT_FALSE(has(swipe.usb.text, "\"kind\":\"tap\""));
    tickle(wiggle, nullptr);
    TEST_ASSERT_TRUE(has(wiggle.usb.text, "\"kind\":\"gesture\",\"did\":\"tickle\""));
    TEST_ASSERT_FALSE(has(wiggle.usb.text, "\"kind\":\"tap\""));
  }
}

// The resistive panel misses readings under a light press, so a
// panel touch ends only after 50 ms without contact. A press that flickers
// is one tap; a new press after a real lift, past a bounce's
// TouchGesture::kBounceMs, is another.
static void test_a_flickering_touch_is_one_tap() {
  TEST_ASSERT_EQUAL_UINT32(50, app::Device::kTouchReleaseMs);
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
  const char* tap = "{\"t\":\"ev\",\"kind\":\"tap\",";
  for (uint32_t ms = 0; ms < 300; ms += 2) {  // 10 ms in contact, 10 ms not; last contact at 288
    r.hal.real = ms;
    r.hal.touching = ms / 10 % 2 == 0;
    r.kit.tick();
  }
  r.hal.touching = false;
  r.hal.real = 337;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(0, count(r.usb.text, tap));
  r.hal.real = 338;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, tap));
  r.hal.real = 700;
  r.hal.touching = true;
  r.kit.tick();
  r.hal.real = 750;
  r.hal.touching = false;
  r.kit.tick();
  r.hal.real = 800;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(2, count(r.usb.text, tap));
}

// A panel that says the finger lifted ends the touch at once: its tap
// goes out on the pass that hears it, not 50 ms after the last contact.
static void test_a_lift_the_panel_reports_taps_at_once() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
  const char* tap = "{\"t\":\"ev\",\"kind\":\"tap\",";
  for (uint32_t ms = 0; ms <= 80; ms += 20) {
    r.hal.real = ms;
    r.hal.touching = true;
    r.kit.tick();
  }
  r.hal.touching = false;
  r.hal.lifted = true;
  r.hal.real = 81;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, tap));
}

// One firm press is one poke. On the owner's board a firm finger bounced:
// the panel said it lifted, then touched again, while it was still down, and
// one press gave 2 to 4 taps 150 to 400 ms apart. A touch that goes down
// within TouchGesture::kBounceMs of the last one's lift, near where that one
// was, is the same press: it gives no tap, no boop on the nose and no
// gesture (dbg.state's touch.last says `bounce`). Two taps half a second
// apart are two, and a stroke that lifts for 100 ms on its way is one stroke.
static void test_a_press_that_bounces_is_one_poke() {
  TEST_ASSERT_EQUAL_UINT32(300, app::TouchGesture::kBounceMs);
  TEST_ASSERT_EQUAL_INT(40, app::TouchGesture::kBouncePx);
  const char* tap = "{\"t\":\"ev\",\"kind\":\"tap\",";
  // The panel in contact at (x, y) from `from` to `to` ms, then saying it
  // lifted, a pass every 10 ms.
  const auto press = [](Rig& r, int x, int y, uint32_t from, uint32_t to) {
    r.hal.touchX = x, r.hal.touchY = y;
    for (uint32_t ms = from; ms <= to; ms += 10) {
      r.hal.real = ms;
      r.hal.touching = true;
      r.kit.tick();
    }
    r.hal.touching = false;
    r.hal.lifted = true;
    r.hal.real = to + 1;
    r.kit.tick();
  };
  const auto rig = [](Rig& r) {
    r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
    r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
    r.usb.text.clear();
  };
  {  // As the log had it: four taps' worth, 150 to 400 ms apart, the finger drifting.
    Rig r;
    rig(r);
    press(r, 160, 100, 0, 60);
    press(r, 163, 102, 150, 230);
    press(r, 158, 104, 400, 440);
    press(r, 161, 101, 700, 800);
    TEST_ASSERT_EQUAL_INT_MESSAGE(1, count(r.usb.text, tap), r.usb.text.c_str());
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"gesture\""));
    r.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE(has(r.usb.text, "\"was\":\"bounce\""));
  }
  {  // The slowest it went: four taps' worth, let go 400 ms apart.
    Rig r;
    rig(r);
    for (uint32_t from = 0; from <= 1200; from += 400) press(r, 160, 100, from, from + 120);
    TEST_ASSERT_EQUAL_INT_MESSAGE(1, count(r.usb.text, tap), r.usb.text.c_str());
  }
  // A finger that jabs 0.2 to 0.38 s apart goes on past a press's bounces
  // (TouchGesture::kBounces): from there each jab is a tap, those just past
  // kBounceMs too, until it rests.
  for (const uint32_t apart : {200u, 250u, 300u, 350u, 380u}) {
    Rig r;
    rig(r);
    for (uint32_t i = 0; i < 10; ++i) press(r, 160, 100, i * apart, i * apart + 70);
    TEST_ASSERT_GREATER_OR_EQUAL_INT_MESSAGE(7, count(r.usb.text, tap), r.usb.text.c_str());
    const int jabs = count(r.usb.text, tap);
    press(r, 160, 100, 6000, 6060);  // rested: a firm press again, one poke
    press(r, 160, 100, 6200, 6260);
    TEST_ASSERT_EQUAL_INT(jabs + 1, count(r.usb.text, tap));
  }
  {  // On the nose: one boop, and nothing of the bounces.
    Rig r;
    rig(r);
    press(r, 160, 134, 0, 60);
    press(r, 160, 134, 200, 260);
    TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "\"did\":\"nose\""));
    TEST_ASSERT_FALSE(has(r.usb.text, tap));
  }
  {  // Two taps half a second apart, and two the bounce's window apart in place but far apart.
    Rig r;
    rig(r);
    press(r, 160, 100, 0, 80);
    press(r, 160, 100, 500, 580);
    TEST_ASSERT_EQUAL_INT(2, count(r.usb.text, tap));
    press(r, 100, 150, 700, 760);
    TEST_ASSERT_EQUAL_INT(3, count(r.usb.text, tap));
  }
  {  // A stroke across the body that lifts for 100 ms on its way.
    Rig r;
    rig(r);
    uint32_t ms = 0;
    for (int x = 90; x <= 230; x += 4, ms += 20) {
      if (x == 170) {  // the lift, and 100 ms later the finger again
        r.hal.touching = false, r.hal.lifted = true, r.hal.real = ms, r.kit.tick();
        ms += 100;
      }
      r.hal.touchX = x, r.hal.touchY = 120, r.hal.touching = true, r.hal.real = ms;
      r.kit.tick();
    }
    r.hal.touching = false, r.hal.lifted = true, r.hal.real = ms, r.kit.tick();
    r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
    TEST_ASSERT_EQUAL_INT_MESSAGE(1, count(r.usb.text, "\"kind\":\"gesture\",\"did\":\"stroke\""), r.usb.text.c_str());
    TEST_ASSERT_FALSE(has(r.usb.text, tap));
  }
}

// The 50 ms runs on real time, so a panel touch still ends, and
// taps at once, while a tool has the clock frozen.
static void test_a_touch_ends_while_the_clock_is_frozen() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
  const char* tap = "{\"t\":\"ev\",\"kind\":\"tap\",";
  for (uint32_t ms = 200; ms <= 400; ms += 5) {
    r.hal.real = ms;
    r.hal.touching = ms < 300;  // last contact at 295
    r.kit.tick();
    if (ms == 340) {
      TEST_ASSERT_EQUAL_INT(0, count(r.usb.text, tap));
      r.usbLine("{\"t\":\"dbg.state\"}");
      TEST_ASSERT_TRUE(has(r.usb.text, "\"touch\":{\"down\":true"));
    }
  }
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, tap));
  TEST_ASSERT_EQUAL_UINT32(1000, r.kit.now());  // still frozen
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"touch\":{\"down\":false"));
}

// BOOT held is push-to-talk: talk_on once it has been down
// 400 ms, with listening on screen at once, and talk_off on release, with
// no tap. Listening then waits for the reply.
static void test_a_physical_hold_is_push_to_talk() {
  Rig r;
  r.usbLine("{\"t\":\"state\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
  r.hal.boot = true;
  r.kit.tick();
  r.hal.real = 399;
  r.kit.tick();
  TEST_ASSERT_FALSE(has(r.usb.text, "\"t\":\"ev\""));
  r.hal.real = 400;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "\"t\":\"ev\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"talk_on\",\"did\":\"listening\"}\n"));
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":{\"anim\":\"listening\""));
  r.hal.real = 2000;
  r.kit.tick();
  r.hal.boot = false;
  r.hal.real = 2100;
  r.kit.tick();
  TEST_ASSERT_EQUAL_INT(2, count(r.usb.text, "\"t\":\"ev\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"talk_off\"}\n"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":{\"anim\":\"listening\",\"left_ms\":8000,"));
  // The reply, a `say`, ends it and plays.
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\"}}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"take\":\"word.success.done__happy\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":\"proud\""));
}

// The Mac's own `listening` shows the design it names, or
// one the device picks when it names none it has, never the last one;
// stop_listening ends it.
static void test_the_macs_listening_and_the_empty_reaction() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"listening\",\"play\":\"now\",\"args\":{\"variant\":3}}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":{\"anim\":\"listening\",\"left_ms\":38000,\"variant\":3}"));
  r.usbLine("{\"t\":\"do\",\"name\":\"stop_listening\",\"play\":\"now\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"listening\",\"play\":\"now\",\"args\":{\"variant\":9}}");  // happy has three: not the last
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":{\"anim\":\"listening\",\"left_ms\":38000,\"variant\":"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"variant\":3}"));
  r.usbLine("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\"}}");  // refused while listening
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"anim\":\"listening\""));
  r.usbLine("{\"t\":\"do\",\"name\":\"stop_listening\",\"play\":\"now\"}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));
}

// A clock a tool froze runs again after 60 s with no
// dbg.* message, from where it stopped, so a tool that dies mid-run can't
// leave the board still: no-app, blinks and BOOT all need a moving clock.
// Traffic from the Mac doesn't count; the simulator's own start stays frozen.
static void test_a_frozen_clock_runs_again_after_60s_without_debug() {
  Rig r;
  r.hal.real = 100000;
  r.kit.tick();
  TEST_ASSERT_EQUAL_UINT32(0, r.kit.now());  // started frozen: not a tool's doing
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":5000}");
  r.hal.real = 130000;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.hal.real = 159999;
  r.kit.tick();
  TEST_ASSERT_EQUAL_UINT32(5000, r.kit.now());
  r.hal.real = 160000;
  r.kit.tick();
  r.hal.real = 160250;
  TEST_ASSERT_EQUAL_UINT32(5250, r.kit.now());
  // dbg.reset freezes it too, and any dbg.* message holds it another 60 s.
  r.usbLine("{\"t\":\"dbg.reset\"}");
  r.hal.real = 200000;
  r.usbLine("{\"t\":\"dbg.state\"}");
  r.hal.real = 259999;
  r.kit.tick();
  TEST_ASSERT_EQUAL_UINT32(0, r.kit.now());
  r.hal.real = 260000;
  r.kit.tick();
  r.hal.real = 261000;
  TEST_ASSERT_EQUAL_UINT32(1000, r.kit.now());
}

static void test_shot_is_header_then_base64() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.shot\"}");
  size_t nl = r.usb.text.find('\n');
  TEST_ASSERT_TRUE(has(r.usb.text.substr(0, nl), "\"bytes\":77312"));
  std::string body = r.usb.text.substr(nl + 1);
  TEST_ASSERT_EQUAL_UINT32(77312 / 3 * 4 + 4 + 1, body.size());  // padded, plus the newline
}

// dbg.light holds the backlight until the next state.
// dbg.clock may move a frozen clock back, even while an animation plays:
// the device carries on at once (it used to spin in the sound effects),
// and the face is the look again.
static void test_the_clock_can_go_back_mid_animation() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":9001}");
  r.usbLine("{\"t\":\"do\",\"name\":\"wake_up\",\"play\":\"now\",\"args\":{\"loops\":2}}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":4201}");
  for (uint32_t t = 4251; t <= 9000; t += 50) {
    char step[64];
    std::snprintf(step, sizeof(step), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(t));
    r.usbLine(step);
  }
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"clock\":{\"now\":8951,"));
}

static void test_light_holds_the_backlight_until_the_next_state() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.light\",\"bl\":40}");
  TEST_ASSERT_EQUAL(40, r.hal.bl);
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"bl\":40"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");  // eased back over the blend
  TEST_ASSERT_EQUAL(255, r.hal.bl);
}

// With the clock running, motion redraws at most every
// 16 ms of real time, however fast the loop runs. A frozen clock checks
// on every step, so scenario frames stay exact. The excited working
// design's sparks and keys step 3 ms apart (810 and 813 ms), so uncapped
// its picture changes faster.
static void test_motion_redraws_at_most_every_16ms() {
  for (bool running : {true, false}) {
    Rig r;
    r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"excited\"}");
    if (running) r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
    r.dev.takeFrame();
    int frames = 0, last = 0, gap = 1000;
    for (int ms = 1; ms <= 2000; ++ms) {
      if (running) ++r.hal.real, r.kit.tick();
      else r.usbLine("{\"t\":\"dbg.clock\",\"step\":1}");
      if (!r.dev.takeFrame()) continue;
      ++frames;
      if (ms - last < gap) gap = ms - last;
      last = ms;
    }
    TEST_ASSERT_TRUE(frames > 10);
    if (running) TEST_ASSERT_GREATER_OR_EQUAL(16, gap);
    else TEST_ASSERT_LESS_THAN(16, gap);
  }
}

// A frame is drawn only when the picture changes. The
// designs step a few times a second, so with the clock running every frame
// drawn is a new picture, fewer than one a second asleep. And the screen always
// shows what drawing afresh would: stepping a frozen clock, which checks
// on every step, it matches a second rig that takes a dbg.shot (which
// draws afresh) after every step, pixel for pixel.
static void test_a_still_picture_isnt_redrawn() {
  struct Case {
    const char* base;
    const char* reaction;
    int ms;
    int most;  // frames in 3 s; 3000 / 16 = 187 without the check
  };
  const Case cases[] = {
      {"{\"t\":\"state\",\"base\":\"asleep\"}", nullptr, 2400, 20},
      {"{\"t\":\"state\",\"base\":\"working\",\"busy\":3}", nullptr, 1200, 40},
      {"{\"t\":\"state\",\"base\":\"working\"}", "{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\"}}", 1200, 90},
  };
  for (const Case& c : cases) {
    const std::string name = std::string(c.base) + (c.reaction ? c.reaction : "");
    Rig r, fresh;
    for (Rig* x : {&r, &fresh}) {
      x->usbLine(c.base);
      if (c.reaction) x->usbLine(c.reaction);
      x->usbLine("{\"t\":\"dbg.clock\",\"step\":600}");  // past the dissolve from resting, at power-on
    }
    for (int ms = 2; ms <= c.ms + 2; ms += 2) {
      r.usbLine("{\"t\":\"dbg.clock\",\"step\":2}");
      fresh.usbLine("{\"t\":\"dbg.clock\",\"step\":2}");
      fresh.usb.text.clear();
      fresh.usbLine("{\"t\":\"dbg.shot\"}");
      if (r.px != fresh.px) TEST_FAIL_MESSAGE(("stale frame at " + std::to_string(ms) + " ms: " + name).c_str());
    }
    if (c.reaction) r.usbLine(c.reaction);  // from the start again, with the clock running
    r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
    r.dev.takeFrame();
    std::vector<uint8_t> last = r.px;
    int frames = 0, pictures = 0;
    for (int ms = 0; ms < 3000; ++ms) {
      ++r.hal.real;
      r.kit.tick();
      if (!r.dev.takeFrame()) continue;
      ++frames;
      if (r.px != last) ++pictures, last = r.px;
    }
    TEST_ASSERT_EQUAL_MESSAGE(pictures, frames, name.c_str());
    TEST_ASSERT_TRUE_MESSAGE(frames > 0 && frames <= c.most, name.c_str());
  }
}

// Repeated state heartbeats refresh liveness without drawing
// an unchanged canvas. Changed status text and recovery still draw at once,
// even when the frozen clock has not advanced.
static void test_repeated_states_dont_redraw_the_picture() {
  const char* states[] = {
      "{\"t\":\"state\",\"base\":\"asleep\"}",
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2}",
      "{\"t\":\"state\",\"attn\":{\"agent\":\"claude\",\"project\":\"boop\",\"name\":\"Fix a test\",\"id\":1}}",
  };
  for (const char* state : states) {
    Rig r;
    r.usbLine(state);
    r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
    const std::vector<uint8_t> before = r.px;
    r.dev.takeFrame();
    for (int i = 0; i < 20; ++i) {
      r.usbLine(state);
      TEST_ASSERT_FALSE_MESSAGE(r.dev.takeFrame(), state);
      TEST_ASSERT_TRUE(r.px == before);
    }
    // The identical state still replaces the debug pattern immediately.
    r.usbLine("{\"t\":\"dbg.pattern\",\"fill\":3}");
    r.dev.takeFrame();
    r.usbLine(state);
    TEST_ASSERT_TRUE(r.dev.takeFrame());
    TEST_ASSERT_TRUE(r.px == before);
    // And after no app it still reconnects, even with the same model.
    r.usbLine("{\"t\":\"dbg.clock\",\"step\":30000}");
    if (state == states[0]) {  // a sleeping Boop sleeps on until a touch
      TEST_ASSERT_TRUE(r.screen() == "face");
      r.usbLine("{\"t\":\"dbg.press\",\"ms\":100}");
      r.usbLine("{\"t\":\"dbg.clock\",\"step\":200}");
    }
    TEST_ASSERT_TRUE(r.screen() == "no_app");
    r.dev.takeFrame();
    r.usbLine(state);
    TEST_ASSERT_TRUE(r.dev.takeFrame());
    TEST_ASSERT_TRUE(r.screen() != "no_app");
  }

  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":500}");  // the strip, faded in
  r.dev.takeFrame();
  const std::vector<uint8_t> before = r.px;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":2}");
  TEST_ASSERT_TRUE(r.dev.takeFrame());
  TEST_ASSERT_TRUE(r.px != before);
  r.usbLine(states[2]);
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
  r.dev.takeFrame();
  const std::vector<uint8_t> needsYou = r.px;
  r.usbLine("{\"t\":\"state\",\"attn\":{\"agent\":\"claude\",\"project\":\"boop\",\"name\":\"Fix another test\",\"id\":1}}");
  TEST_ASSERT_TRUE(r.dev.takeFrame());
  TEST_ASSERT_TRUE(r.px != needsYou);
}

// internal/VERIFICATION.md §8: a press draws at once, and the 16 ms
// redraw cap doesn't hold it back. With the clock running and a
// loop pass every ms, the first frame that differs from the unpressed face
// after a BOOT press comes on the same ms as with a frozen clock, which
// draws every step.
static void test_the_redraw_cap_doesnt_delay_a_press() {
  const int n = int(app::Behaviour::kPressEaseMs);
  for (const char* base : {"idle", "working"}) {
    // Frames from ms 0 to n after a press at t = 500 (or none), each
    // checked against `ref`; returns them, or the first ms that differs.
    auto run = [&](bool press, bool running, const std::vector<std::vector<uint8_t>>* ref, int& first) {
      std::vector<std::vector<uint8_t>> frames;
      Rig r;
      std::string state = std::string("{\"t\":\"state\",\"base\":\"") + base + "\"}";
      r.usbLine(state.c_str());
      r.usbLine("{\"t\":\"dbg.clock\",\"step\":500}");
      if (running) r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
      r.hal.boot = press;
      first = -1;
      for (int ms = 0; ms < n; ++ms) {
        if (ms == 0 || running) {
          r.kit.tick();
        } else {
          r.usbLine("{\"t\":\"dbg.clock\",\"step\":1}");
        }
        if (r.dev.takeFrame() && ref && first < 0 && r.px != (*ref)[size_t(ms)]) first = ms;
        frames.push_back(r.px);
        ++r.hal.real;
      }
      return frames;
    };
    int frozen = -1, running = -1;
    std::vector<std::vector<uint8_t>> still = run(false, false, nullptr, frozen);
    run(true, false, &still, frozen);
    run(true, true, &still, running);
    TEST_ASSERT_TRUE_MESSAGE(frozen >= 0, base);  // the dip shows on the press's own ms
    TEST_ASSERT_EQUAL_INT_MESSAGE(frozen, running, base);
  }
}

// dbg.state's `alert`: when needs you's performance last started for a
// new needs-you, or null.
static std::string alertOf(Rig& r) {
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  size_t i = r.usb.text.find("\"alert\":");
  if (i == std::string::npos) return "missing";
  size_t j = r.usb.text.find_first_of(",}", i);
  return r.usb.text.substr(i + 8, j - i - 8);
}

// The performance, knocks and ding, once per needs-you,
// nothing more while it waits; a different needs-you plays it again.
static void test_needs_you_shows_and_alerts_once() {
  Rig r;
  TEST_ASSERT_EQUAL_STRING("null", alertOf(r).c_str());
  const char* landing = "{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"landing\"}}";
  r.usbLine(landing);
  TEST_ASSERT_EQUAL_STRING("needs_you", r.screen().c_str());
  TEST_ASSERT_EQUAL_STRING("0", alertOf(r).c_str());
  for (uint32_t t : {20000u, 40000u, 60000u, 80000u, 100000u, 120000u, 140000u}) {
    char step[64];
    std::snprintf(step, sizeof(step), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(t));
    r.usbLine(step);
    r.usbLine(landing);
  }
  TEST_ASSERT_EQUAL_STRING("0", alertOf(r).c_str());
  // A different project alerts again, and so does a different needs-you
  // with the same names: the Mac numbers each one in `attn.id`.
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"site\",\"id\":4}}");
  TEST_ASSERT_EQUAL_STRING("140000", alertOf(r).c_str());
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"site\",\"more\":1,\"id\":4}}");
  TEST_ASSERT_EQUAL_STRING("140000", alertOf(r).c_str());
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":150000}");
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"site\",\"id\":5}}");
  TEST_ASSERT_EQUAL_STRING("150000", alertOf(r).c_str());
  TEST_ASSERT_TRUE(has(r.usb.text, "\"attn\":{\"agent\":\"codex\",\"project\":\"Site\",\"name\":\"\",\"more\":0,\"id\":5}"));
  // The thread's name, when the Mac sends one, is read and shown back; a
  // new name alone is the same needs-you, and doesn't alert again.
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"site\",\"name\":\"Fix the hero\",\"id\":5}}");
  TEST_ASSERT_EQUAL_STRING("150000", alertOf(r).c_str());
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"project\":\"Site\",\"name\":\"Fix the hero\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"approve\""));  // none said, none shown back
  // What it asks of you (`attn.kind`) is read and shown back, and an
  // unknown kind is none; the kind alone is the same needs-you.
  r.usb.text.clear();
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"site\",\"name\":\"Fix the hero\",\"id\":5,\"kind\":\"plan\"}}");
  TEST_ASSERT_EQUAL_STRING("150000", alertOf(r).c_str());
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"id\":5,\"kind\":\"plan\""));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"site\",\"id\":5,\"kind\":\"later\"}}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"id\":5}"));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\"}");
  TEST_ASSERT_EQUAL_STRING("face", r.screen().c_str());
  // Muted, nothing sounds.
  Rig m;
  m.usbLine("{\"t\":\"state\",\"base\":\"working\",\"vol\":0,\"attn\":{\"agent\":\"codex\",\"project\":\"landing\"}}");
  runClock(m, 0, 8000);
  TEST_ASSERT_EQUAL(0, int(m.hal.effects.size()));
}

static void test_power_on_shows_no_app_until_a_state() {
  Rig r;
  TEST_ASSERT_EQUAL_STRING("no_app", r.screen().c_str());
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_EQUAL_STRING("face", r.screen().c_str());
  r.usbLine("{\"t\":\"dbg.reset\"}");
  TEST_ASSERT_EQUAL_STRING("face", r.screen().c_str());
}

// Pins that a touch with no app is the board's alone: the Mac, on Bluetooth and
// silent for 30 s, hears no tap or gesture, then or when it returns, and the
// return sends no new message.
static void test_alone_nothing_is_emitted_as_if_the_mac_heard() {
  Rig r;
  const char* idle = "{\"t\":\"state\",\"base\":\"idle\",\"vol\":0}";
  const auto press = [&](uint32_t at) {
    char step[64];
    std::snprintf(step, sizeof(step), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(at));
    r.usbLine(step);
    r.hal.boot = true;
    r.kit.tick();
    std::snprintf(step, sizeof(step), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(at + 60));
    r.usbLine(step);
    r.hal.boot = false;
    r.kit.tick();
    std::snprintf(step, sizeof(step), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(at + 600));
    r.usbLine(step);
  };
  r.kit.connected();
  r.bleLine(idle);
  r.kit.tick();
  press(1000);  // with the Mac there, it hears: the rig is sound
  TEST_ASSERT_TRUE(has(r.ble.text, "\"kind\":\"tap\""));
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":40000}");
  TEST_ASSERT_EQUAL_STRING("no_app", r.screen().c_str());
  r.ble.text.clear();
  r.usb.text.clear();
  press(40000);
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":120,\"ms\":40}");
  runClock(r, 40700, 41000);
  TEST_ASSERT_EQUAL_STRING("no_app", r.screen().c_str());
  TEST_ASSERT_FALSE(has(r.ble.text, "\"t\":\"ev\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"t\":\"ev\""));
  r.bleLine(idle);
  r.kit.tick();
  TEST_ASSERT_FALSE(has(r.ble.text, "\"t\":\"ev\""));  // the return tells of nothing
}

// No app after 30 s of silence. dbg.state says "no_app" while the plug shows;
// the face rests at full light until it falls asleep alone.
static void test_no_app_after_30s_of_silence() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":29999}");
  TEST_ASSERT_EQUAL_STRING("face", r.screen().c_str());
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":30000}");
  TEST_ASSERT_EQUAL_STRING("no_app", r.screen().c_str());
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":30150}");
  TEST_ASSERT_EQUAL(255, r.hal.bl);
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"screen\":\"no_app\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"bl\":255"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_EQUAL_STRING("face", r.screen().c_str());
}

// An animation plays its loops, then ends; a newer one
// replaces it.
static void test_reaction_plays_then_ends_and_a_new_one_replaces_it() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"wake_up\",\"play\":\"now\"}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  const uint32_t wake = testface::loopMs(render::Mood::kHappy, render::SceneState::kWakeUp);
  TEST_ASSERT_TRUE(has(r.usb.text, ("\"moment\":{\"anim\":\"wake_up\",\"left_ms\":" + std::to_string(wake) + ",").c_str()));
  r.usbLine("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\",\"variant\":1,\"size\":3,\"ttl\":5}}");  // args it doesn't know are ignored
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  // One loop of happy's first task-complete design.
  const uint32_t loop = testface::loopMs(render::Mood::kHappy, render::SceneState::kTaskComplete);
  auto left = [](uint32_t ms) { return "\"anim\":\"task_complete\",\"left_ms\":" + std::to_string(ms) + ","; };
  TEST_ASSERT_TRUE(has(r.usb.text, left(loop).c_str()));
  // `loops` says how many, held to 1–6: missing, 0 or
  // not a number reads as 1, one too big for an int as 6, and a fraction
  // as its whole loops.
  const struct {
    const char* loops;
    uint32_t times;
  } cases[] = {{"3", 3}, {"9", 6}, {"0", 1}, {"-2", 1}, {"\"many\"", 1}, {"true", 1}, {"99999999999", 6},
               {"1e10", 6}, {"-1e10", 1}, {"2.5", 2}, {"6.9", 6}, {"0.5", 1}};
  for (const auto& c : cases) {
    r.usbLine((std::string("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\","
                           "\"variant\":1,\"loops\":") + c.loops + "}}").c_str());
    r.usb.text.clear();
    r.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, left(c.times * loop).c_str()), c.loops);
  }
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(loop) + "}").c_str());  // the last, one loop, is over
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));
  // Names it doesn't have, the removed animations and the old `cheer`
  // and `wiggle` among them, are skipped `unknown` (linkkit/SPEC.md §3),
  // with any `say` they carried.
  for (const char* gone : {"moonwalk", "oops", "happy", "levelup", "yawn", "nod", "thinking", "shrug", "idle", "terminal",
                           "cheer", "wiggle"}) {
    std::string line = std::string("{\"t\":\"do\",\"id\":8,\"name\":\"") + gone +
                       "\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}";
    r.usb.text.clear();
    r.usbLine(line.c_str());
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":8,\"how\":\"skipped\","
                                             "\"why\":\"unknown\"}}\n"), gone);
    r.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));
  }
  TEST_ASSERT_EQUAL(0, int(r.hal.said.size()));
  // A reaction's `say` plays on its own.
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
}

// stop_listening with nothing to stop, or a name the
// device doesn't have, is skipped: whatever is playing carries on.
static void test_a_reaction_with_nothing_to_play_is_ignored() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\"}}");
  r.usbLine("{\"t\":\"do\",\"name\":\"stop_listening\",\"play\":\"now\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"shrug\",\"play\":\"now\"}");  // removed: ignored
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":{\"anim\":\"task_complete\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"rx\":{\"state\":1,\"do\":3}"));
  TEST_ASSERT_EQUAL(0, r.hal.hushes);
}

static void test_reset_forgets_the_mac_and_freezes_at_0() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"x\"}}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":5000}");
  r.usbLine("{\"t\":\"dbg.reset\"}");
  TEST_ASSERT_EQUAL(0u, r.kit.now());
  TEST_ASSERT_EQUAL_STRING("face", r.screen().c_str());
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"idle\""));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"attn\":null"));
}

// A reaction's `say` names a take by id, which reaches the
// player with the volume; dbg.state reports it. `{}`, an id the
// device doesn't have and the old syllable fields are still a `say`, but
// play nothing.
static void test_say_reaches_the_player() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":7}");
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"phrase.setback.aw-nuts__sad\"}}}");
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  const voice::Say& l = r.hal.said[0];
  TEST_ASSERT_EQUAL(voice::takeIndex("phrase.setback.aw-nuts__sad"), l.take);
  TEST_ASSERT_EQUAL(7, l.vol);
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"audio\":{\"playing\":true,\"take\":\"phrase.setback.aw-nuts__sad\",\"out\":{"));
  // A tap's poke plays, and the `say` plays on under it.
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":50}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL(0, r.hal.hushes);
  for (const char* none : {"{}", "{\"take\":\"banana\"}", "{\"take\":7}", "{\"syl\":\"ba po\",\"word\":\"done\"}"}) {
    Rig q;
    q.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
    q.usbLine("{\"t\":\"do\",\"name\":\"listening\",\"play\":\"now\"}");
    q.usbLine((std::string("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":") + none + "}}").c_str());
    TEST_ASSERT_EQUAL_MESSAGE(0, int(q.hal.said.size()), none);
    q.usb.text.clear();
    q.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE_MESSAGE(has(q.usb.text, "\"moment\":null"), none);  // the reply: it ends listening
    TEST_ASSERT_TRUE_MESSAGE(has(q.usb.text, "\"audio\":{\"playing\":false,\"take\":null,"), none);
  }
}

// A face on its own (a `mood`, no `anim`, no `say`) plays
// that face for its `loops` and is answered `done` when it's over.
static void test_a_face_on_its_own_plays_and_ends() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":0}");
  r.usbLine("{\"t\":\"state\",\"base\":\"working\"}");
  r.usbLine("{\"t\":\"do\",\"id\":4,\"name\":\"react\",\"play\":\"now\",\"args\":{\"mood\":\"grumpy\",\"loops\":2}}");
  TEST_ASSERT_EQUAL(0, int(r.hal.said.size()));
  const uint32_t loop = testface::loopMs(render::Mood::kGrumpy, render::SceneState::kWorking);
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(2 * loop - 1) + "}").c_str());
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":\"grumpy\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"ended\""));
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(2 * loop) + "}").c_str());
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":4,\"how\":\"done\"}}\n"));
}

// A react with only `say` plays the `say`, bubble and
// voice, over the face showing; no animation starts. The `say` stops when
// the bubble goes.
// A reaction's `mood` is its expression, which
// dbg.state reports as `expr` while it plays; an unknown one is ignored,
// and the `say` plays as usual.
static void test_a_reaction_carries_its_expression() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":0}");
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"happy\"}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":null"));
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.talk-bye.ciao__calm\"},\"mood\":\"grumpy\"}}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"mood\":\"happy\""));  // the state's mood is kept
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":\"grumpy\""));
  // The `say` (Ciao, 489 ms) is over at 1689 ms; the face holds a loop of
  // the working design in grumpy, whose clock started with the state at 0.
  const uint32_t loop = testface::loopMs(render::Mood::kGrumpy, render::SceneState::kWorking);
  auto exprAt = [&](uint32_t t) {
    r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t) + "}").c_str());
    r.usb.text.clear();
    r.usbLine("{\"t\":\"dbg.state\"}");
    return has(r.usb.text, "\"expr\":\"grumpy\"");
  };
  TEST_ASSERT_TRUE(489 + app::Behaviour::kBubbleReadMs < loop);
  TEST_ASSERT_TRUE(exprAt(1400));
  TEST_ASSERT_TRUE(exprAt(loop - 1));
  TEST_ASSERT_FALSE(exprAt(loop));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":null"));
  // `loops`: two, from a boundary, end at the second one after it; over
  // 6 holds 6.
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"grumpy\",\"loops\":2}}");
  TEST_ASSERT_TRUE(exprAt(3 * loop - 1));
  TEST_ASSERT_FALSE(exprAt(3 * loop));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"happy\"}");  // no "no app" meanwhile
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"grumpy\",\"loops\":9}}");
  TEST_ASSERT_TRUE(exprAt(9 * loop - 1));
  TEST_ASSERT_FALSE(exprAt(9 * loop));
  // Unknown: no expression, and the `say` still plays.
  size_t said = r.hal.said.size();
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"cheerful\"}}");
  TEST_ASSERT_EQUAL(int(said + 1), int(r.hal.said.size()));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":null"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"audio\":{\"playing\":true"));
}

static void test_a_say_on_its_own_plays() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"audio\":{\"playing\":true,\"take\":\"word.success.done__happy\""));
  // "Done"'s 638 ms + 1.2 s: the bubble goes, and the `say` with it.
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1837}");
  TEST_ASSERT_EQUAL(0, r.hal.hushes);
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1838}");
  TEST_ASSERT_EQUAL(1, r.hal.hushes);
  // With no `say` and no animation, nothing happens.
  r.usbLine("{\"t\":\"do\",\"name\":\"stop_listening\",\"play\":\"now\"}");
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  // A `say` of two takes: both play, one after the other,
  // and the status names the first.
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"nonverbal.frustration.tsk__sad\",\"then\":\"borrowed.basta__sad\"}}}");
  TEST_ASSERT_EQUAL(2, int(r.hal.said.size()));
  TEST_ASSERT_TRUE(r.hal.said.back().then >= 0);
  TEST_ASSERT_TRUE(r.hal.said.back().b.len > 0);
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"audio\":{\"playing\":true,\"take\":\"nonverbal.frustration.tsk__sad\""));
}

static void test_mute_and_needs_you_keep_it_silent() {
  const char* states[] = {
      "{\"t\":\"state\",\"base\":\"idle\",\"vol\":0}",
      "{\"t\":\"state\",\"base\":\"idle\",\"attn\":{\"agent\":\"claude\",\"project\":\"x\"}}",
  };
  for (const char* st : states) {
    for (const char* mo : {"{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\",\"say\":{\"take\":\"word.success.done__happy\"}}}",
                           "{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}"}) {
      Rig r;
      r.usbLine(st);
      r.usbLine(mo);
      TEST_ASSERT_EQUAL(0, int(r.hal.said.size()));
    }
  }
  // Muted, the mouth still moves, at its voice window: only the sound goes.
  Rig r;
  r.usbLine(states[0]);
  r.usbLine("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\",\"variant\":1,\"say\":{\"take\":\"word.success.done__happy\"}}}");
  const uint32_t voice = testface::voiceMs(render::Mood::kHappy, render::SceneState::kTaskComplete, 0);
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(voice) + "}").c_str());
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"audio\":{\"playing\":true,\"take\":\"word.success.done__happy\""));
  TEST_ASSERT_EQUAL(0, int(r.hal.said.size()));
  // A `say` stops when mute arrives while it plays.
  Rig q;
  q.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  q.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  TEST_ASSERT_EQUAL(1, int(q.hal.said.size()));
  q.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0}");
  TEST_ASSERT_EQUAL(1, q.hal.hushes);
}

// A `say` playing when something starts needing you is
// hushed, and needs you's own sounds, all alerts, play in its place.
static void test_needs_you_hushes_a_say_for_its_alert() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":100}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"attn\":{\"agent\":\"claude\",\"project\":\"x\"}}");
  TEST_ASSERT_EQUAL(1, r.hal.hushes);
  r.hal.effects.clear();
  runClock(r, 110, 8000);
  TEST_ASSERT_TRUE(played(r.hal, "ding"));
  for (const voice::Effect& e : r.hal.effects) TEST_ASSERT_FALSE(e.duck);  // no `say` turns it down
}

// A reaction with an `id` gets one `ended` once all of it
// is over, on the link it came in on, saying how: done, cut and why, or
// skipped and why. Muting doesn't stop it. A reaction with no `id` gets none.
static void test_a_reaction_with_an_id_is_answered_when_it_ends() {
  Rig r;
  // Idle's second variation, a long loop (`variant`).
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  r.usbLine("{\"t\":\"do\",\"id\":5,\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\"}}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0}");  // hushed, but it plays on
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1840}");  // the `say` is over: 640 ms + 1.2 s
  // The face holds a loop of the idle design in proud.
  const uint32_t loop = testface::loopMs(render::Mood::kProud, render::SceneState::kIdle, 1);
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(loop - 1) + "}").c_str());
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"ended\""));
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(loop) + "}").c_str());
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":5,\"how\":\"done\"}}\n"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"do\",\"id\":6,\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":50}");  // a tap's poke doesn't cut it
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_FALSE(has(r.usb.text, "\"id\":6,"));
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(loop + 3000) + "}").c_str());
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":6,\"how\":\"done\"}}\n"));
  r.usbLine("{\"t\":\"do\",\"id\":7,\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  r.usbLine("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\"}}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":7,\"how\":\"cut\",\"why\":\"now\"}}\n"));
  r.usbLine("{\"t\":\"do\",\"id\":8,\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"attn\":{\"agent\":\"claude\",\"project\":\"x\"}}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":8,\"how\":\"cut\",\"why\":\"needs_you\"}}\n"));
  r.usbLine("{\"t\":\"do\",\"id\":9,\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":9,\"how\":\"skipped\",\"why\":\"needs_you\"}}\n"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  r.usbLine("{\"t\":\"do\",\"id\":10,\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  r.usbLine("{\"t\":\"dbg.reset\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":10,\"how\":\"cut\",\"why\":\"reset\"}}\n"));
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":60000}");
  TEST_ASSERT_EQUAL_INT(6, count(r.usb.text, "\"kind\":\"ended\""));  // one each, and none without an id

  // Over Bluetooth: back over Bluetooth, and not on USB.
  Rig b;
  b.kit.connected();
  const char* state = "{\"t\":\"state\",\"base\":\"idle\"}";
  const char* reaction = "{\"t\":\"do\",\"id\":3,\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}";
  b.kit.handleLine(state, std::strlen(state), linkkit::Link::kBle);
  b.kit.handleLine(reaction, std::strlen(reaction), linkkit::Link::kBle);
  b.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1840}");
  TEST_ASSERT_TRUE(has(b.ble.text, "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":3,\"how\":\"done\"}}\n"));
  TEST_ASSERT_FALSE(has(b.usb.text, "\"kind\":\"ended\""));
}

// A message is at most 512 bytes. The board and the native simulator both
// read their messages through LineReader, so a longer one is dropped whole on
// both, and the next message is read as usual.
static void test_messages_over_512_bytes_are_dropped() {
  auto state = [](const char* base, size_t bytes) {
    std::string s = std::string("{\"t\":\"state\",\"base\":\"") + base + "\",\"pad\":\"";
    s += std::string(bytes - s.size() - 2, 'x') + "\"}";
    return s;
  };
  Rig r;
  linkkit::LineReader reader;
  auto feed = [&](const std::string& line) {
    TEST_ASSERT_TRUE(line.size() <= 520);
    for (char c : line + "\n") {
      if (reader.feed(c)) r.kit.handleLine(reader.line(), reader.length(), linkkit::Link::kUsb);
    }
    r.kit.tick();
  };
  std::string at512 = state("working", 512), at513 = state("asleep", 513);
  TEST_ASSERT_EQUAL(512, int(at512.size()));
  TEST_ASSERT_EQUAL(513, int(at513.size()));
  feed(at512);
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"working\""));
  r.usb.text.clear();
  feed(at513);
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"working\""));  // dropped
  r.usb.text.clear();
  feed(state("asleep", 100));
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"asleep\""));
}

// `vol` is held to 0–10 once, as it arrives, and a `say`
// plays at it. However far out (past an int's range too), and a fraction
// as its whole part; anything but a number reads as the default.
static void test_volume_is_held_in_range() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":15}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"vol\":10,"));
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  TEST_ASSERT_EQUAL(10, r.hal.said[0].vol);
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":-3}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"vol\":0,"));
  const struct {
    const char* vol;
    const char* reads;
  } vols[] = {{"99999999999", "\"vol\":10,"}, {"-1e10", "\"vol\":0,"}, {"9.9", "\"vol\":9,"}, {"\"3\"", "\"vol\":6,"}};
  for (const auto& v : vols) {
    r.usbLine((std::string("{\"t\":\"state\",\"base\":\"idle\",\"vol\":") + v.vol + "}").c_str());
    r.usb.text.clear();
    r.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, v.reads), v.vol);
  }
}

// The face's design plays its sounds as its clock runs, at
// the state's volume, and dbg.state and dbg.ping say so.
static void test_the_face_plays_its_designs_sounds() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"happy\",\"vol\":4}");
  uint32_t loop = testface::loopMs(render::Mood::kHappy, render::SceneState::kWorking, 0);
  runClock(r, 0, 2 * loop - 10);
  const int two = 2;  // the stub face's tick as each of the two loops starts
  TEST_ASSERT_EQUAL(two, int(r.hal.effects.size()));
  TEST_ASSERT_EQUAL(4, int(r.hal.effects[0].vol));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  char fx[64];
  std::snprintf(fx, sizeof(fx), "\"fx\":{\"sent\":%d,\"last\":\"%s\"}", two,
                testface::clips().at(r.hal.effects.back().clip).name);
  TEST_ASSERT_TRUE(has(r.usb.text, fx));
  r.usbLine("{\"t\":\"dbg.ping\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"fx\":\""));
  // Muted: the sounds stop and no more are sent.
  int stops = r.hal.effectStops;
  size_t sent = r.hal.effects.size();
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"happy\",\"vol\":0}");
  TEST_ASSERT_TRUE(r.hal.effectStops > stops);
  runClock(r, 2 * loop, 3 * loop);
  TEST_ASSERT_EQUAL(int(sent), int(r.hal.effects.size()));
}

// Needs you stops the last design's sounds and plays its own, ending in
// the ding; asleep is silent.
static void test_needs_you_plays_its_ding_and_asleep_is_quiet() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\"}");
  runClock(r, 0, 500);
  int stops = r.hal.effectStops;
  r.hal.effects.clear();
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"landing\"}}");
  TEST_ASSERT_TRUE(r.hal.effectStops > stops);
  runClock(r, 510, 8000);
  TEST_ASSERT_TRUE(played(r.hal, "ding"));
  for (const voice::Effect& e : r.hal.effects) TEST_ASSERT_FALSE(e.duck);  // no `say` turns it down
  Rig a;
  a.usbLine("{\"t\":\"state\",\"base\":\"asleep\"}");
  runClock(a, 0, 20000);
  TEST_ASSERT_EQUAL(0, int(a.hal.effects.size()));
}

// A test pattern is silent: dbg.pattern stops the face's sounds.
static void test_a_test_pattern_is_silent() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\"}");
  runClock(r, 0, 300);
  int stops = r.hal.effectStops;
  r.usbLine("{\"t\":\"dbg.pattern\"}");
  TEST_ASSERT_TRUE(r.hal.effectStops > stops);
  size_t sent = r.hal.effects.size();
  runClock(r, 310, 6000);
  TEST_ASSERT_EQUAL(int(sent), int(r.hal.effects.size()));
}

// A face that draws natively has no canvas, 76.8 KB the gel never draws
// into, until dbg.pattern asks for one: then the board takes it from its
// surface memory (Hal::allocateSurface), the pattern draws on it and it
// stays. With no memory for it, the pattern answers ok:false and shows
// nothing. The board's main gives the canvas only to a face that draws it.
static void test_a_native_face_has_a_canvas_only_for_the_pattern() {
  struct Spare : FakeHal {
    bool none = false;
    void* allocateSurface(size_t bytes) override {
      return none && bytes == size_t(render::kWidth) * render::kHeight ? nullptr : FakeHal::allocateSurface(bytes);
    }
  };
  for (bool none : {false, true}) {
    Spare hal;
    hal.none = none;
    Capture usb;
    auto face = std::make_unique<testface::WrappedFace>();
    face->native = true;
    app::Device dev{hal, nullptr, std::move(face)};
    linkkit::Kit kit{hal, dev, true};
    kit.setOut(linkkit::Link::kUsb, &usb);
    kit.tick();
    TEST_ASSERT_TRUE(dev.ready());
    TEST_ASSERT_NULL(dev.canvas().pixels());
    const char* fill = "{\"t\":\"dbg.pattern\",\"fill\":3}";
    kit.handleLine(fill, std::strlen(fill), linkkit::Link::kUsb);
    kit.tick();
    if (none) {
      TEST_ASSERT_NULL(dev.canvas().pixels());
      TEST_ASSERT_TRUE(has(usb.text, "{\"t\":\"dbg.pattern\",\"ok\":false}"));
      continue;
    }
    TEST_ASSERT_NOT_NULL(dev.canvas().pixels());
    TEST_ASSERT_EQUAL_UINT8(3, dev.canvas().pixels()[size_t(render::kWidth) * render::kHeight - 1]);
    TEST_ASSERT_TRUE(has(usb.text, "{\"t\":\"dbg.pattern\"}"));
  }
}

// `state`'s `when` is the Mac's tags, and the board adds busy or frantic
// from `busy` (render::busyTags); a tag it doesn't know is left out.
// dbg.state reports them, with the idle and helper counts.
static void test_a_state_carries_its_tags_and_counts() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":4,\"idle\":2,\"helpers\":3,\"when\":[\"morning\",\"someday\",\"party\"]}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"idle\":2,\"helpers\":3,\"when\":[\"morning\",\"party\",\"frantic\"]"));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":2}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"idle\":0,\"helpers\":0,\"when\":[\"busy\"]"));
}

// `state`'s `act` says what the agents are doing while
// working, or chat's stage, which dbg.state reports (null for none, or one
// the device doesn't know); a pinned variation (dbg.look) is the act's, held to its
// variations.
static void test_a_state_carries_what_the_agents_do() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"calm\"}");
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"working\",\"act\":null,\"mood\":\"calm\",\"look_variant\":2,"));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"act\":\"analyzing\",\"mood\":\"calm\"}");
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  // The stub face has one analyzing design.
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"working\",\"act\":\"analyzing\",\"mood\":\"calm\",\"look_variant\":1,"));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"act\":\"juggling\"}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"act\":null,"));
  // Chat's stage comes in `act` too: working, off the desk.
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"act\":\"chat_wondering\"}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"base\":\"working\",\"act\":\"chat_wondering\","));
}

// A do names its design by `name`, its variation by
// `variant` when it's one for the reaction's facts (`outcome`), else
// the device picks one of those; dbg.state says which plays.
static void test_reactions_read_their_facts() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  // The stub face's finishes: the first a success, the second a failure.
  const struct {
    const char* reaction;
    const char* reads;
  } cases[] = {
      {"{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"failure\"}}", "\"anim\":\"task_complete\",\"left_ms\":5400,\"variant\":2}"},
      {"{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"variant\":1,\"outcome\":\"success\"}}", "\"variant\":1}"},
      {"{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"variant\":2}}", "\"variant\":2}"},
      {"{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\",\"variant\":2,\"loops\":2}}", "\"anim\":\"task_complete\",\"left_ms\":10800,\"variant\":1}"},
      {"{\"t\":\"do\",\"name\":\"reply_ready\",\"play\":\"now\"}", "\"anim\":\"reply_ready\",\"left_ms\":3000,\"variant\":1}"},
  };
  for (const auto& c : cases) {
    r.usbLine(c.reaction);
    r.usb.text.clear();
    r.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, c.reads), c.reaction);
  }
}

// While listening waits, a wake-up, the brain's finish without a
// `say`, a face on its own and a name the device doesn't know (an older
// Mac's `starting` among them) leave it be; a `say`, or stop_listening,
// ends it.
static void test_only_the_reply_ends_the_macs_listening() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"do\",\"name\":\"listening\",\"play\":\"now\"}");
  for (const char* other :
       {"{\"t\":\"do\",\"name\":\"wake_up\",\"play\":\"now\"}",
        "{\"t\":\"do\",\"id\":4,\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\"}}",
        "{\"t\":\"do\",\"name\":\"reply_ready\",\"play\":\"now\"}",
        "{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"mood\":\"proud\"}}",
        "{\"t\":\"do\",\"name\":\"oops\",\"play\":\"now\"}",
        "{\"t\":\"do\",\"name\":\"starting\",\"play\":\"now\",\"args\":{\"ctx\":\"new_task\"}}"}) {
    r.usbLine(other);
    r.usb.text.clear();
    r.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, "\"moment\":{\"anim\":\"listening\""), other);
  }
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":null"));
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\"}}");
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"expr\":\"proud\""));
}

// A `say` that comes with an animation reaches the player at
// its design's voice window, at the volume then, with its bubble; one a tap
// or "needs you" stops first never plays, and the `say` playing when it
// arrives stops at once.
static void test_a_finishs_say_starts_at_its_voice_window() {
  const uint32_t voice = testface::voiceMs(render::Mood::kHappy, render::SceneState::kTaskComplete, 0);
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":5}");
  r.usbLine("{\"t\":\"do\",\"name\":\"react\",\"play\":\"now\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");  // a `say` playing
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  r.usbLine("{\"t\":\"do\",\"id\":3,\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\","
            "\"variant\":1,\"say\":{\"take\":\"phrase.setback.aw-nuts__sad\"}}}");
  TEST_ASSERT_EQUAL(1, r.hal.hushes);  // it replaces the `say` playing
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"audio\":{\"playing\":false,\"take\":null,"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":7}");
  runClock(r, 10, voice - 10);
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(voice) + "}").c_str());
  TEST_ASSERT_EQUAL(2, int(r.hal.said.size()));
  TEST_ASSERT_EQUAL(voice::takeIndex("phrase.setback.aw-nuts__sad"), r.hal.said[1].take);
  TEST_ASSERT_EQUAL(7, r.hal.said[1].vol);  // the volume when it starts
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"audio\":{\"playing\":true,\"take\":\"phrase.setback.aw-nuts__sad\","));
  // Tapped before its window, the `say` still plays over the poke; cut by
  // needs you, it never plays.
  for (const char* stop : {"tap", "needs"}) {
    Rig q;
    q.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
    q.usbLine("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\",\"variant\":1,\"say\":{\"take\":\"word.success.done__happy\"}}}");
    const bool tap = !std::strcmp(stop, "tap");
    if (tap) {
      q.usbLine("{\"t\":\"dbg.press\",\"ms\":50}");
    } else {
      q.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"attn\":{\"agent\":\"claude\",\"project\":\"x\"}}");
    }
    runClock(q, 100, voice + 500);
    TEST_ASSERT_EQUAL_MESSAGE(tap ? 1 : 0, int(q.hal.said.size()), stop);
  }
}

// Taps in a row, counted by the device: the first two
// poke, the third spams, and 3 s after the last a new run pokes again.
static void test_taps_in_a_row_poke_then_spam() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  const char* expect[] = {"poked", "poked", "tap_spam", "tap_spam"};
  uint32_t t = 0;
  for (const char* anim : expect) {
    r.usbLine("{\"t\":\"dbg.press\",\"ms\":50}");
    t += 100;
    r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t) + "}").c_str());
    r.usb.text.clear();
    r.usbLine("{\"t\":\"dbg.state\"}");
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, (std::string("\"moment\":{\"anim\":\"") + anim).c_str()), anim);
    t += 900;
    r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t) + "}").c_str());
  }
  t += app::Behaviour::kTapRunMs;
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t) + "}").c_str());
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":50}");
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t + 100) + "}").c_str());
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":{\"anim\":\"poked\""));
}

// The sounds follow the design drawn: what the agents are
// doing, and each animation, from its own start. Those that play once
// (a finish) sound in their first loop only, however many loops the finish
// plays; a silent one (a wake-up, a poke) stops the last design's.
static void test_the_sounds_follow_every_design() {
  using render::Mood;
  using render::SceneState;
  auto only = [](const std::vector<voice::Effect>& fx, const char* clip) {
    for (const voice::Effect& e : fx)
      if (e.clip != testface::clips().index(clip)) return false;
    return true;
  };
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"act\":\"terminal\",\"mood\":\"focused\"}");
  uint32_t loop = testface::loopMs(Mood::kFocused, SceneState::kTerminal, 0);
  runClock(r, 0, 2 * loop);
  TEST_ASSERT_TRUE(r.hal.effects.size() > 0);
  TEST_ASSERT_TRUE(only(r.hal.effects, "tick"));
  // A finish of three loops: its sound, once, which a `say` never turns down.
  uint32_t at = 2 * loop + 10;
  r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(at) + "}").c_str());
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"act\":\"terminal\",\"mood\":\"focused\"}");
  r.hal.effects.clear();
  r.usbLine("{\"t\":\"do\",\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"variant\":1,\"loops\":3}}");
  uint32_t doneLoop = testface::loopMs(Mood::kFocused, SceneState::kTaskComplete, 0);
  for (uint32_t t = at + 10; t <= at + 3 * doneLoop - 20; t += 10) {
    if ((t - at) % 9000 < 10) r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"act\":\"terminal\",\"mood\":\"focused\"}");
    r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t) + "}").c_str());
  }
  TEST_ASSERT_EQUAL(1, int(r.hal.effects.size()));
  TEST_ASSERT_TRUE(only(r.hal.effects, "tone"));
  TEST_ASSERT_FALSE(r.hal.effects[0].duck);
  // A wake-up, and a tap's poke: silent, over a working design.
  for (const char* line : {"{\"t\":\"do\",\"name\":\"wake_up\",\"play\":\"now\",\"args\":{\"variant\":1}}", "poke"}) {
    Rig q;
    q.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"calm\"}");
    SceneState s = SceneState::kWakeUp;
    const int stops = q.hal.effectStops;
    if (!std::strcmp(line, "poke")) {
      q.usbLine("{\"t\":\"dbg.press\",\"ms\":50}");
      q.usbLine("{\"t\":\"dbg.clock\",\"freeze\":60}");
      s = SceneState::kPoked;
    } else {
      q.usbLine(line);
    }
    q.hal.effects.clear();
    runClock(q, 70, testface::loopMs(Mood::kCalm, s) - 20);
    TEST_ASSERT_TRUE_MESSAGE(q.hal.effects.empty(), line);
    TEST_ASSERT_TRUE_MESSAGE(q.hal.effectStops > stops, line);
  }
}

// ---- The queue: Boop's rules on LinkKit ------------------------------------

// Sends a do over USB: its id (0 for none), name, play and args.
static void doLine(Rig& r, int id, const char* name, const char* play, const char* args = nullptr) {
  std::string s = "{\"t\":\"do\"";
  if (id) s += ",\"id\":" + std::to_string(id);
  s += std::string(",\"name\":\"") + name + "\",\"play\":\"" + play + "\"";
  if (args) s += std::string(",\"args\":") + args;
  r.usbLine((s + "}").c_str());
}
static void clockAt(Rig& r, uint32_t t) { r.usbLine(("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t) + "}").c_str()); }
static std::string endedLine(int id, const char* how, const char* why = nullptr) {
  std::string s = "{\"t\":\"ev\",\"kind\":\"ended\",\"data\":{\"id\":" + std::to_string(id) + ",\"how\":\"" + how + "\"";
  if (why) s += std::string(",\"why\":\"") + why + "\"";
  return s + "}}\n";
}
static std::string stateOf(Rig& r) {
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  return r.usb.text;
}
static const char* kGo = "{\"say\":{\"take\":\"word.success.done__happy\"}}";  // 638 ms, then 1.2 s of bubble

constexpr const char* kAsking = R"({"t":"state","vol":5,"attn":{"agent":"codex","project":"site","id":7}})";
constexpr const char* kNudge = R"({"attn":7,"say":{"take":"word.attention.hey__calm"}})";
constexpr const char* kRing = R"({"attn":7,"ring":true})";

static void test_a_reminder_rings_once_without_restarting_the_request() {
  Rig r;
  r.usbLine(kAsking);
  clockAt(r, 26000);
  TEST_ASSERT_TRUE(played(r.hal, "ding"));
  const auto opening = r.hal.effects.back();
  r.hal.effects.clear();
  const auto frame = r.px;
  doLine(r, 1, "react", "if_free", kRing);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  TEST_ASSERT_EQUAL(1, int(r.hal.effects.size()));
  const auto repeat = r.hal.effects.front();
  TEST_ASSERT_EQUAL(opening.clip, repeat.clip);
  TEST_ASSERT_EQUAL(opening.gain, repeat.gain);
  TEST_ASSERT_EQUAL(opening.pitch, repeat.pitch);
  TEST_ASSERT_EQUAL(5, repeat.vol);
  TEST_ASSERT_FALSE(repeat.duck);
  TEST_ASSERT_TRUE(frame == r.px);
  TEST_ASSERT_EQUAL_STRING("0", alertOf(r).c_str());
  const int stops = r.hal.effectStops;
  r.usbLine(R"({"t":"state","vol":5,"attn":{"id":7,"project":"renamed","more":2}})");
  TEST_ASSERT_EQUAL(stops, r.hal.effectStops);
  TEST_ASSERT_EQUAL_STRING("0", alertOf(r).c_str());
  TEST_ASSERT_EQUAL_STRING("needs_you", r.screen().c_str());
  TEST_ASSERT_TRUE(r.hal.said.empty());
  r.usbLine(R"({"t":"state","base":"idle"})");
  TEST_ASSERT_TRUE(r.hal.effectStops > stops);
  doLine(r, 2, "react", "if_free", kRing);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "nothing")));
  r.usbLine(R"({"t":"state","attn":{"id":8}})");
  doLine(r, 3, "react", "if_free", kRing);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(3, "skipped", "needs_you")));
  TEST_ASSERT_EQUAL(1, int(r.hal.effects.size()));
}

static void test_a_reminder_is_strictly_scoped_and_immediate() {
  Rig r;
  r.usbLine(kAsking);
  for (const char* args : {R"({"ring":true})", R"({"attn":7,"ring":false})", R"({"attn":7,"ring":1})",
                           R"({"attn":7,"ring":"true"})", R"({"attn":7,"ring":null})", R"({"attn":"7","ring":true})",
                           R"({"attn":0,"ring":true})", R"({"attn":7,"ring":true,"mood":"proud"})",
                           R"({"attn":7,"ring":true,"say":{"take":"word.attention.hey__calm"}})"}) {
    r.usb.text.clear();
    doLine(r, 1, "react", "if_free", args);
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, endedLine(1, "skipped", "nothing")), args);
  }
  doLine(r, 2, "react", "now", kRing);
  doLine(r, 3, "react", "next", kRing);
  doLine(r, 4, "task_complete", "if_free", kRing);
  for (int id = 2; id <= 4; ++id) TEST_ASSERT_TRUE(has(r.usb.text, endedLine(id, "skipped", "nothing")));
  TEST_ASSERT_TRUE(r.hal.said.empty());
  TEST_ASSERT_TRUE(r.hal.effects.empty());
}

static void test_a_nudge_belongs_to_one_live_request() {
  Rig r;
  r.usbLine(kAsking);
  clockAt(r, 2200);
  doLine(r, 1, "react", "if_free", kNudge);
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  TEST_ASSERT_EQUAL(voice::takeIndex("word.attention.hey__calm"), r.hal.said.front().take);
  TEST_ASSERT_EQUAL(5, r.hal.said.front().vol);
  TEST_ASSERT_EQUAL_STRING("needs_you", r.screen().c_str());
  clockAt(r, 2300);
  const auto before = r.hal.effects.size();
  doLine(r, 10, "react", "if_free", kRing);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(10, "skipped", "busy")));
  TEST_ASSERT_EQUAL(before, r.hal.effects.size());
  r.usbLine(kAsking);
  r.usbLine(R"({"t":"state","attn":{"id":7,"agent":"codex","project":"renamed","more":2,"kind":"question"}})");
  TEST_ASSERT_EQUAL_STRING("0", alertOf(r).c_str());
  TEST_ASSERT_TRUE(has(stateOf(r), "\"audio\":{\"playing\":true"));
  TEST_ASSERT_EQUAL(0, r.hal.hushes);
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  // A second request takes the screen and cancels the first one's voice.
  r.usbLine(R"({"t":"state","attn":{"id":8}})");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "cut", "needs_you")));
  TEST_ASSERT_EQUAL(1, r.hal.hushes);
  doLine(r, 2, "react", "if_free", kNudge);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "needs_you")));
  doLine(r, 3, "react", "if_free", R"({"attn":8,"say":{"take":"word.attention.hey__calm"}})");
  TEST_ASSERT_EQUAL(2, int(r.hal.said.size()));
  r.usbLine(R"({"t":"state","base":"working"})");
  TEST_ASSERT_EQUAL(2, r.hal.hushes);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(3, "cut", "needs_you")));
  doLine(r, 4, "react", "if_free", kNudge);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(4, "skipped", "nothing")));
  TEST_ASSERT_EQUAL(2, int(r.hal.said.size()));
}

static void test_a_nudge_never_answers_the_mic_or_bypasses_silence() {
  Rig r;
  r.usbLine(kAsking);
  doLine(r, 1, "listening", "now");
  doLine(r, 2, "react", "if_free", kNudge);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "listening")));
  doLine(r, 10, "react", "if_free", kRing);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(10, "skipped", "listening")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":{\"anim\":\"listening\""));
  doLine(r, 3, "stop_listening", "if_free");
  TEST_ASSERT_TRUE(r.hal.said.empty());
  for (const char* state :
       {R"({"t":"state","attn":{"id":7},"vol":0})", R"({"t":"state","attn":{"id":7},"when":["oncall"]})",
        R"({"t":"state","attn":{"id":7},"when":["speaking"]})"}) {
    Rig s;
    s.usbLine(kAsking);
    doLine(s, 1, "react", "if_free", kNudge);
    s.usbLine(state);
    TEST_ASSERT_EQUAL_MESSAGE(1, s.hal.hushes, state);
    doLine(s, 2, "react", "if_free", kNudge);
    TEST_ASSERT_TRUE_MESSAGE(has(s.usb.text, endedLine(2, "skipped", "needs_you")), state);
    doLine(s, 3, "react", "if_free", kRing);
    TEST_ASSERT_TRUE_MESSAGE(has(s.usb.text, endedLine(3, "skipped", "needs_you")), state);
    TEST_ASSERT_TRUE_MESSAGE(s.hal.effects.empty(), state);
    TEST_ASSERT_EQUAL_MESSAGE(1, int(s.hal.said.size()), state);
  }
  clockAt(r, 31000);
  doLine(r, 4, "react", "if_free", kNudge);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(4, "skipped", "no_app")));
  doLine(r, 11, "react", "if_free", kRing);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(11, "skipped", "no_app")));
  TEST_ASSERT_TRUE(r.hal.said.empty());
  Rig down;
  down.usbLine(kAsking);
  down.usbLine(R"({"t":"dbg.imu","ax":0,"ay":0,"az":1000})");
  runClock(down, 0, 2000);
  down.usbLine(R"({"t":"dbg.imu","ax":0,"ay":0,"az":-1000})");
  runClock(down, 2010, 4000);
  doLine(down, 5, "react", "if_free", kNudge);
  TEST_ASSERT_TRUE(has(down.usb.text, endedLine(5, "skipped", "facedown")));
  doLine(down, 6, "react", "if_free", kRing);
  TEST_ASSERT_TRUE(has(down.usb.text, endedLine(6, "skipped", "facedown")));
  TEST_ASSERT_TRUE(down.hal.said.empty());
}

static void test_a_nudge_only_accepts_one_take_and_a_positive_request_number() {
  Rig r;
  r.usbLine(kAsking);
  for (const char* id : {"null", "true", "\"7\"", "7.1", "0", "-1", "2147483648"}) {
    const auto args = std::string(R"({"attn":)") + id + R"(,"say":{"take":"word.attention.hey__calm"}})";
    r.usb.text.clear();
    doLine(r, 1, "react", "if_free", args.c_str());
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, endedLine(1, "skipped", "nothing")), id);
  }
  doLine(r, 2, "react", "if_free",
         R"({"attn":7,"say":{"take":"word.attention.hey__calm","then":"word.success.done__happy"}})");
  doLine(r, 3, "react", "if_free", R"({"attn":7,"say":{"take":"word.attention.hey__calm"},"mood":"happy"})");
  doLine(r, 4, "task_complete", "if_free", kNudge);
  doLine(r, 5, "react", "next", kNudge);
  doLine(r, 6, "react", "now", kNudge);
  for (int id = 2; id <= 6; ++id) TEST_ASSERT_TRUE(has(r.usb.text, endedLine(id, "skipped", "nothing")));
  doLine(r, 7, "react", "if_free", R"({"attn":7,"say":{"take":"unknown"}})");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(7, "skipped", "needs_you")));
  TEST_ASSERT_TRUE(r.hal.said.empty());
}

// A reaction with nothing left to play once its `say` and
// bubble have played (the take, then 1.2 s) ends done then, and the
// brain's next one, waiting in the queue, starts at that millisecond, however
// the clock steps. One whose face holds on rests half a second after its
// bubble, then the face may be replaced.
static void test_a_reaction_waits_for_the_say_before_it() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");  // a long loop for the face to hold
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  doLine(r, 1, "react", "next", kGo);
  clockAt(r, 100);
  doLine(r, 2, "react", "next", "{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\",\"loops\":3}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"turn\":{\"holder\":{\"id\":1,\"name\":\"react\",\"resting\":false},"
                                   "\"waiting\":[{\"id\":2,\"name\":\"react\",\"left_ms\":5000}]}"));
  clockAt(r, 1837);
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  clockAt(r, 3000);  // a jump: it started at 1838 all the same
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  TEST_ASSERT_EQUAL(2, int(r.hal.said.size()));
  std::string st = stateOf(r);
  TEST_ASSERT_TRUE(has(st, "\"audio\":{\"playing\":false,\"take\":\"word.success.done__happy\""));  // its take played 1838–2476
  TEST_ASSERT_TRUE(has(st, "\"expr\":\"proud\""));
  TEST_ASSERT_TRUE(has(st, "\"holder\":{\"id\":2,\"name\":\"react\",\"resting\":false}"));
  clockAt(r, 4175);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"resting\":false"));
  clockAt(r, 4176);  // 1838 + 1838 + 500: it rests, its face holding its loops
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":{\"id\":2,\"name\":\"react\",\"resting\":true}"));
  // A face with no `say` rests 1.2 s in, and the half second.
  Rig f;
  f.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");  // a long loop
  f.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  doLine(f, 3, "react", "next", "{\"mood\":\"grumpy\",\"loops\":3}");
  clockAt(f, 1699);
  TEST_ASSERT_TRUE(has(stateOf(f), "\"resting\":false"));
  clockAt(f, 1700);
  TEST_ASSERT_TRUE(has(stateOf(f), "\"resting\":true"));
}

// A reaction whose face holds on after its `say` rests
// half a second after its bubble goes (Device::kReactGapMs, the pause the
// Mac left before LinkKit), so the next reaction takes over then, and not
// at the bubble's last millisecond.
static void test_the_next_reaction_waits_half_a_second_after_a_bubble() {
  TEST_ASSERT_EQUAL_UINT32(500, app::Device::kReactGapMs);
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");  // a long loop for the face to hold
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  doLine(r, 1, "react", "next", "{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\",\"loops\":3}");
  clockAt(r, 100);
  doLine(r, 2, "react", "next", kGo);
  clockAt(r, 1838);  // the bubble goes
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":{\"id\":1,\"name\":\"react\",\"resting\":false}"));
  clockAt(r, 2337);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"waiting\":[{\"id\":2,"));
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  clockAt(r, 2338);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":{\"id\":2,\"name\":\"react\",\"resting\":false}"));
  TEST_ASSERT_EQUAL(2, int(r.hal.said.size()));
}

// A reaction's `sign`: its words as the fonts draw them, at most 18 glyphs
// (app::kSignGlyphs), cut at a word with ".." (render::cutAt); dbg.state
// says it while it's up. A `react` with one rests only once it's down, so
// the next can't take it down before it's been read (Behaviour::kSignMinMs).
static void test_a_reaction_holds_up_its_sign() {
  TEST_ASSERT_EQUAL_INT(18, app::kSignGlyphs);
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 1, "react", "next", "{\"sign\":\"  bye bye   code \"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"sign\":\"bye bye   code\""));
  doLine(r, 2, "react", "next", "{\"say\":{},\"mood\":\"proud\"}");
  clockAt(r, app::Behaviour::kSignMinMs - 1);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":{\"id\":1,"));
  clockAt(r, app::Behaviour::kSignMinMs);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"sign\":null"));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":{\"id\":2,"));
  clockAt(r, 10000);
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 3, "react", "now", "{\"sign\":\"still broken after all that\"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"sign\":\"still broken\xE2\x80\xA6\""));
  doLine(r, 4, "react", "now", "{\"sign\":\"caf\xC3\xA9\\nna\xC3\xAFve \xC2\xB7 \xE2\x9C\x93\"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"sign\":\"cafe naive \xC2\xB7 ?\""));
  // Not a string, or nothing but spaces: no sign, and nothing to play.
  doLine(r, 5, "react", "now", "{\"sign\":42}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(5, "skipped", "nothing")));
  doLine(r, 6, "react", "now", "{\"sign\":\"   \"}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(6, "skipped", "nothing")));
}

// `notice` (you named it in your prompt) plays its own design, the brain's
// as a wake-up is: it never rests, so the next reaction waits for its end.
static void test_a_notice_plays_through() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 1, "notice", "next", "{\"sign\":\"that's me!\"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":{\"anim\":\"notice\""));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"sign\":\"that's me!\""));
  const uint32_t loop = testface::loopMs(render::Mood::kHappy, render::SceneState::kNotice, 0);
  TEST_ASSERT_TRUE(loop > 1000);
  doLine(r, 2, "react", "next", "{\"mood\":\"proud\"}");
  clockAt(r, 500);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":{\"id\":1,\"name\":\"notice\""));
  clockAt(r, 6000);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
}

// The brain's finish never rests: the next reaction waits
// until it's over, and one that has waited longer than its ttl is late.
static void test_a_finish_plays_until_it_ends() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 1, "task_complete", "next", "{\"outcome\":\"success\",\"variant\":1}");
  const uint32_t loop = testface::loopMs(render::Mood::kHappy, render::SceneState::kTaskComplete);
  TEST_ASSERT_TRUE(loop > 5100);
  clockAt(r, 100);
  doLine(r, 2, "react", "next", kGo);
  clockAt(r, 5100);
  TEST_ASSERT_FALSE(has(r.usb.text, "\"id\":2,"));
  clockAt(r, 5101);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "late")));
  r.usbLine("{\"t\":\"do\",\"id\":3,\"name\":\"react\",\"ttl\":9000,\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}");
  clockAt(r, 20000);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":null"));  // 3 played from `loop` and is over
  TEST_ASSERT_TRUE(has(r.usb.text, "\"rx\":{\"state\":1,\"do\":3}"));
}

// A rule's reaction (if_free) never cuts a reaction's
// `say`, nor the half second after its bubble: it's skipped busy. Over the
// face held after that it plays, and that reaction is done.
static void test_a_rules_reaction_never_cuts_a_say() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");  // a long loop for the face to hold
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  doLine(r, 1, "react", "next", "{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\",\"loops\":2}");
  clockAt(r, 100);
  doLine(r, 2, "notice", "if_free");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "busy")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":null"));
  clockAt(r, 2000);  // the bubble went at 1838; the reaction rests at 2338
  doLine(r, 5, "wake_up", "if_free");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(5, "skipped", "busy")));
  clockAt(r, 2338);
  doLine(r, 3, "notice", "if_free");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  std::string st = stateOf(r);
  TEST_ASSERT_TRUE(has(st, "\"moment\":{\"anim\":\"notice\""));
  TEST_ASSERT_TRUE(has(st, "\"holder\":{\"id\":3,\"name\":\"notice\""));
}

// An older Mac's `starting`, the start card this board no longer has, is a
// name its `hello.does` doesn't list: the kit skips it at once, `unknown`,
// as it does any such name, and nothing else changes: the look, the
// reaction playing, and the next `do` all go on as before.
static void test_an_older_macs_starting_is_skipped_unknown() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\"}");
  clockAt(r, 100);
  doLine(r, 1, "starting", "if_free", "{\"ctx\":\"compacted\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "skipped", "unknown")));
  std::string st = stateOf(r);
  TEST_ASSERT_TRUE(has(st, "\"moment\":null"));
  TEST_ASSERT_TRUE(has(st, "\"holder\":null"));
  doLine(r, 2, "wake_up", "now");
  r.usb.text.clear();
  doLine(r, 3, "starting", "now", "{\"ctx\":\"session\"}");  // it cuts nothing
  TEST_ASSERT_EQUAL_STRING(endedLine(3, "skipped", "unknown").c_str(), r.usb.text.c_str());
  r.usb.text.clear();
  doLine(r, 0, "starting", "now");  // with no id, not even an `ended`
  TEST_ASSERT_EQUAL_STRING("", r.usb.text.c_str());
  st = stateOf(r);
  TEST_ASSERT_TRUE(has(st, "\"moment\":{\"anim\":\"wake_up\""));
  TEST_ASSERT_TRUE(has(st, "\"holder\":{\"id\":2,\"name\":\"wake_up\""));
  doLine(r, 4, "task_complete", "now", "{\"outcome\":\"success\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "cut", "now")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":{\"anim\":\"task_complete\""));
}

// Why a reaction is skipped: something needs you, no app,
// listening holds the face (a reply excepted), stop_listening with
// nothing to stop, or nothing of it that would play.
static void test_refused_reactions_say_why() {
  Rig n;  // at power-on, no app
  doLine(n, 1, "react", "next", "{\"mood\":\"proud\"}");
  TEST_ASSERT_TRUE(has(n.usb.text, endedLine(1, "skipped", "no_app")));
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"attn\":{\"agent\":\"claude\",\"project\":\"x\"}}");
  doLine(r, 2, "react", "next", kGo);
  doLine(r, 3, "wake_up", "if_free");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "needs_you")));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(3, "skipped", "needs_you")));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 4, "listening", "now");
  doLine(r, 5, "wake_up", "if_free");
  doLine(r, 6, "task_complete", "next", "{\"outcome\":\"success\"}");  // a finish with no `say` is no reply
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(5, "skipped", "listening")));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(6, "skipped", "listening")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":{\"anim\":\"listening\""));
  doLine(r, 7, "stop_listening", "if_free");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(4, "done")));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(7, "done")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":null"));
  doLine(r, 8, "stop_listening", "if_free");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(8, "skipped", "not_listening")));
  doLine(r, 9, "react", "next", "{\"say\":{}}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(9, "skipped", "nothing")));
  // A reply ends listening even when nothing of it can then play.
  doLine(r, 10, "listening", "now");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"attn\":{\"agent\":\"claude\",\"project\":\"x\"}}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":{\"anim\":\"listening\""));  // it plays over needs you
  doLine(r, 11, "react", "next", kGo);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(10, "done")));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(11, "skipped", "needs_you")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"moment\":null"));
}

// Push-to-talk, BOOT's or the Mac's `listening`, drops
// the reactions waiting (they'd end it) with why `mic_on`; BOOT's also
// cuts the one playing, as a tap does, and the Mac's replaces it.
static void test_the_mic_drops_the_reactions_waiting() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 1, "react", "next", kGo);
  doLine(r, 2, "react", "next", kGo);
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":800}");
  for (uint32_t t = 10; t <= 500; t += 10) clockAt(r, t);
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"talk_on\",\"did\":\"listening\"}\n"));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "mic_on")));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "cut", "tap")));
  Rig m;
  m.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(m, 3, "react", "next", kGo);
  doLine(m, 4, "react", "next", kGo);
  doLine(m, 5, "listening", "now");
  TEST_ASSERT_TRUE(has(m.usb.text, endedLine(3, "cut", "now")));
  TEST_ASSERT_TRUE(has(m.usb.text, endedLine(4, "skipped", "mic_on")));
  TEST_ASSERT_TRUE(has(stateOf(m), "\"holder\":{\"id\":5,\"name\":\"listening\",\"resting\":true}"));
}

// A tool's dbg.press over USB is push-to-talk for USB
// alone, so it drops only the reactions USB has waiting. The everyday app on
// Bluetooth never hears that talk_on, so its reaction waiting is left
// alone: it starts once the press cuts the one playing and, a
// reply, ends the listening, as the app's own queued reply did before.
static void test_a_tools_press_drops_only_usbs_waiting_reactions() {
  Rig r;
  const char* react = "{\"t\":\"do\",\"id\":%d,\"name\":\"react\",\"play\":\"next\",\"args\":{\"say\":{\"take\":\"word.success.done__happy\"}}}";
  char line[160];
  r.kit.connected();
  r.bleLine("{\"t\":\"state\",\"base\":\"idle\"}");
  for (int id : {1, 2}) {
    std::snprintf(line, sizeof(line), react, id);
    r.bleLine(line);
  }
  doLine(r, 3, "react", "next", kGo);  // a tool's, over USB
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":800}");
  for (uint32_t t = 10; t <= 500; t += 10) clockAt(r, t);
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"talk_on\",\"did\":\"listening\"}\n"));
  TEST_ASSERT_FALSE(has(r.ble.text, "talk_on"));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(3, "skipped", "mic_on")));
  TEST_ASSERT_TRUE(has(r.ble.text, endedLine(1, "cut", "tap")));
  TEST_ASSERT_FALSE(has(r.ble.text, "\"id\":2,"));
  std::string st = stateOf(r);
  TEST_ASSERT_TRUE(has(st, "\"holder\":{\"id\":2,\"name\":\"react\",\"resting\":false}"));
  TEST_ASSERT_TRUE(has(st, "\"moment\":null"));  // the reply ended listening
}

// A tap's poke that cuts the animation of the one playing ends
// it `cut`, `tap`, once nothing of it plays; the next reaction waiting then
// plays.
static void test_a_tap_cuts_the_holders_animation() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 1, "task_complete", "next", "{\"outcome\":\"success\",\"variant\":1}");
  doLine(r, 2, "react", "next", kGo);
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":50}");
  clockAt(r, 100);
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"poked\",\"data\":{\"src\":\"button\"}}\n"));
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "cut", "tap")));
  std::string st = stateOf(r);
  TEST_ASSERT_TRUE(has(st, "\"moment\":{\"anim\":\"poked\""));  // the `say` plays over the poke
  TEST_ASSERT_TRUE(has(st, "\"holder\":{\"id\":2,"));
  TEST_ASSERT_EQUAL(1, int(r.hal.said.size()));
}

// linkkit/SPEC.md §4 (same id again): each launch of the Mac app starts its
// ids at a random number, so a reaction after a restart can, rarely, reuse an
// id the device still holds from the launch before. That launch is gone:
// its call is forgotten, unanswered, and the new one's end is its own.
static void test_a_new_launchs_reaction_is_its_own() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");  // the idle design's clock from 0
  clockAt(r, 1000);
  doLine(r, 1, "react", "next", "{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\",\"loops\":4}");
  clockAt(r, 4000);
  doLine(r, 1, "react", "next", "{\"say\":{\"take\":\"word.success.done__happy\"},\"mood\":\"proud\"}");  // the new launch's first
  // Its face holds to the idle design's next boundary, or while its `say`
  // plays, whichever is later.
  const uint32_t idle = testface::loopMs(render::Mood::kProud, render::SceneState::kIdle);
  uint32_t end = (4000 / idle + 1) * idle;
  if (end < 4000 + 1838) end = 4000 + 1838;
  clockAt(r, end - 1);
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"ended\""));
  clockAt(r, end);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  clockAt(r, end + 4 * idle);
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "\"kind\":\"ended\""));  // once, and nothing of the old launch's
}

// ---- Latency (dbg.latency) -------------------------------------------------

// Each kind's samples go to the frame that showed them, in the order the
// frames were handed over; p95 is the nearest rank of the latest 32
//, and a burst of one kind before its frame counts from the
// first.
static void test_latency_follows_each_event_to_its_frame() {
  app::Latency l;
  l.mark(app::Latency::kState, 100);
  l.mark(app::Latency::kState, 104);  // the same frame shows both: the first counts
  l.drawn();
  l.handed();
  l.mark(app::Latency::kDo, 110);
  l.drawn();
  l.handed();  // two in flight
  l.shown(130);
  l.shown(150);
  TEST_ASSERT_EQUAL_UINT32(1, l.stats(app::Latency::kState).n);
  TEST_ASSERT_EQUAL_UINT32(30, l.stats(app::Latency::kState).max);
  TEST_ASSERT_EQUAL_UINT32(40, l.stats(app::Latency::kDo).max);
  TEST_ASSERT_EQUAL_UINT32(110, l.stats(app::Latency::kDo).at);
  TEST_ASSERT_EQUAL_UINT32(150, l.stats(app::Latency::kDo).shown);
  TEST_ASSERT_EQUAL_UINT32(20, l.stats(app::Latency::kFrame).max);  // between the two frames shown

  // Frames drawn twice before they're handed over go as one.
  l.mark(app::Latency::kPress, 200);
  l.drawn();
  l.mark(app::Latency::kTap, 205);
  l.drawn();
  l.handed();
  l.shown(220);
  TEST_ASSERT_EQUAL_UINT32(20, l.stats(app::Latency::kPress).max);
  TEST_ASSERT_EQUAL_UINT32(15, l.stats(app::Latency::kTap).max);

  // A third frame in flight drops the oldest's events, uncounted.
  l.clear();
  for (uint32_t t : {300u, 310u, 320u}) {
    l.mark(app::Latency::kPress, t);
    l.drawn();
    l.handed();
  }
  l.shown(330);
  l.shown(340);
  TEST_ASSERT_EQUAL_UINT32(2, l.stats(app::Latency::kPress).n);
  TEST_ASSERT_EQUAL_UINT32(20, l.stats(app::Latency::kPress).max);

  // 100 samples of 1..100 ms: the window holds 69..100, whose nearest-rank
  // p95 is its 31st smallest.
  l.clear();
  for (uint32_t ms = 1; ms <= 100; ++ms) {
    l.mark(app::Latency::kDo, 1000 * ms);
    l.drawn();
    l.handed();
    l.shown(1000 * ms + ms);
  }
  static_assert(app::Latency::kWindow == 32, "the window the p95 below is for");
  TEST_ASSERT_EQUAL_UINT32(100, l.stats(app::Latency::kDo).n);
  TEST_ASSERT_EQUAL_UINT32(99, l.stats(app::Latency::kDo).p95);
  TEST_ASSERT_EQUAL_UINT32(100, l.stats(app::Latency::kDo).max);
}

namespace {
// The frame drawn last, on the panel at real time `at`, if there is one.
void showFrame(Rig& r, uint32_t at) {
  if (r.dev.takeFrame()) r.dev.shown(at);
}
// dbg.latency's reply, as JSON.
JsonDocument latencyOf(Rig& r, bool clear = false) {
  r.usb.text.clear();
  r.usbLine(clear ? "{\"t\":\"dbg.latency\",\"clear\":true}" : "{\"t\":\"dbg.latency\"}");
  JsonDocument d;
  deserializeJson(d, r.usb.text);
  return d;
}
}  // namespace

// With the clock running, each input and message counts from when the
// device knew of it to the frame shown after it: a touch from its press,
// its tap from the injected release (past the pass that saw it), a state
// that changes the picture, a do as it starts. A repeated state changes
// nothing and counts nothing.
static void test_dbg_latency_times_inputs_and_messages() {
  Rig r;
  r.hal.real = 1000;
  r.usbLine("{\"t\":\"dbg.clock\",\"run\":true}");
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1}");
  showFrame(r, 1007);
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1}");
  showFrame(r, 1009);
  JsonDocument d = latencyOf(r);
  TEST_ASSERT_EQUAL_STRING("dbg.latency", d["t"]);
  TEST_ASSERT_EQUAL_UINT32(1000, d["now"].as<uint32_t>());
  TEST_ASSERT_EQUAL_UINT32(1, d["state"]["n"].as<uint32_t>());
  TEST_ASSERT_EQUAL_UINT32(7, d["state"]["max"].as<uint32_t>());
  TEST_ASSERT_EQUAL_UINT32(1000, d["state"]["at"].as<uint32_t>());
  TEST_ASSERT_EQUAL_UINT32(1007, d["state"]["shown"].as<uint32_t>());

  r.hal.real = 2000;
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":100,\"ms\":100}");
  showFrame(r, 2012);
  r.hal.real = 2095;
  r.kit.tick();
  showFrame(r, 2095);
  r.hal.real = 2107;  // the pass that sees the release is 7 ms past it
  r.kit.tick();
  showFrame(r, 2120);
  r.hal.real = 3000;
  r.usbLine("{\"t\":\"do\",\"name\":\"wake_up\",\"play\":\"now\"}");
  showFrame(r, 3004);
  d = latencyOf(r, true);
  TEST_ASSERT_EQUAL_UINT32(12, d["press"]["max"].as<uint32_t>());
  TEST_ASSERT_EQUAL_UINT32(2100, d["tap"]["at"].as<uint32_t>());
  TEST_ASSERT_EQUAL_UINT32(20, d["tap"]["max"].as<uint32_t>());
  TEST_ASSERT_EQUAL_UINT32(4, d["do"]["max"].as<uint32_t>());
  TEST_ASSERT_TRUE(d["frame"]["n"].as<uint32_t>() >= 3);  // between the four frames above, at least
  d = latencyOf(r);  // cleared once said
  for (const char* k : {"press", "tap", "state", "do", "frame"}) TEST_ASSERT_EQUAL_UINT32(0, d[k]["n"].as<uint32_t>());
}

// A tap says where it came from (`src`: the screen or BOOT), and BOOT
// while an agent sits idle says the board handed it over (`handoff`).
static void test_a_tap_says_where_it_came_from() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"idle\":1}");
  r.usbLine("{\"t\":\"dbg.press\",\"ms\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"handoff\",\"data\":{\"src\":\"button\"}}\n"));
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":5000}");
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":100,\"ms\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":200}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"poked\",\"data\":{\"src\":\"screen\"}}\n"));
}

// Whether `first` is in the text, and before `then`.
static bool before(const std::string& text, const std::string& first, const std::string& then) {
  const size_t a = text.find(first), b = text.find(then);
  return a != std::string::npos && b != std::string::npos && a < b;
}

// A touch that travels is a stroke: the board plays gesture's stroke and
// tells the Mac (`ev gesture`, did its name).
static void test_a_stroke_is_a_gesture() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":100,\"y\":120,\"to_x\":220,\"to_y\":120,\"ms\":400}");
  for (int i = 0; i < 8; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":60}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"stroke\"}\n"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"from\":[100,120]"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"was\":\"stroke\"}"));
}

// The board's own reaction as dbg.state says: its animation and variation,
// "none" for none.
static std::string momentOf(Rig& r) {
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.state\"}");
  JsonDocument d;
  deserializeJson(d, r.usb.text);
  if (d["moment"].isNull()) return "none";
  return d["moment"]["anim"].as<std::string>() + " " + std::to_string(d["moment"]["variant"].as<int>());
}

// A touch from (160, 60) straight down to (160, 200) over `ms`, on a frozen
// clock from 1000 ms, a reading every `stepMs`, until `until`.
static void strokeDown(Rig& r, uint32_t ms, uint32_t stepMs, uint32_t until) {
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
  char line[96];
  std::snprintf(line, sizeof(line), "{\"t\":\"dbg.touch\",\"x\":160,\"y\":60,\"to_x\":160,\"to_y\":200,\"ms\":%u}",
                unsigned(ms));
  r.usbLine(line);
  for (uint32_t t = 1000 + stepMs; t <= until; t += stepMs) {
    std::snprintf(line, sizeof(line), "{\"t\":\"dbg.clock\",\"freeze\":%u}", unsigned(t));
    r.usbLine(line);
  }
}

// A quick stroke on the body, one that lets go still moving fast, is the
// stroke it is, however fast: the Mac hears a stroke (`ev gesture`, did
// `stroke`), no swipe and no tap, and the face plays its stroke's design, as
// for a slow one. dbg.state's touch.last says where the last touch went
// down and was last, how long that took, whether it began on the body and
// what it was, to check a panel's axes and speeds by; there is none before
// the first.
static void test_a_fast_stroke_on_the_body_is_a_stroke() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"last\":null"));
  strokeDown(r, 160, 40, 1400);
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"stroke\"}\n"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"did\":\"swipe\""));
  const std::string swiped = momentOf(r);
  // Let go at 1160: its last reading was at 1120, three quarters of the way.
  TEST_ASSERT_TRUE(has(r.usb.text,
                       "\"last\":{\"from\":[160,60],\"to\":[160,165],\"ms\":120,\"body\":true,\"was\":\"stroke\"}"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"k\":\"gesture\""));
  TEST_ASSERT_EQUAL_STRING("gesture 2", swiped.c_str());  // gesture's second variation, the stroke
  // The same stroke, slowly: the same design.
  Rig slow;
  strokeDown(slow, 900, 100, 2000);
  TEST_ASSERT_TRUE(has(slow.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"stroke\"}\n"));
  TEST_ASSERT_EQUAL_STRING(swiped.c_str(), momentOf(slow).c_str());
}

// Only a tap on the body pokes (Face::bodyAt). One off it, on the strip or
// on the empty screen, does nothing at all: no poke, no dip, nothing to the
// Mac. dbg.state's touch.last says it wasn't on the body.
static void test_only_a_tap_on_the_body_pokes() {
  // The face at 1050 with no touch, and under a finger down since 1000.
  const auto settled = [](Rig& r) {
    r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
    r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
    r.usb.text.clear();
  };
  Rig still;
  settled(still);
  still.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1050}");
  still.dev.takeFrame();
  Rig r;
  settled(r);
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":100,\"ms\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1050}");
  r.dev.takeFrame();
  TEST_ASSERT_TRUE(r.px != still.px);  // the dip under the finger
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1200}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"poked\",\"data\":{\"src\":\"screen\"}}\n"));
  TEST_ASSERT_TRUE(has(momentOf(r), "poked"));
  TEST_ASSERT_TRUE(has(r.usb.text, "\"body\":true,\"was\":\"tap\""));
  for (const char* off : {"{\"t\":\"dbg.touch\",\"x\":160,\"y\":222,\"ms\":100}",   // the strip
                          "{\"t\":\"dbg.touch\",\"x\":20,\"y\":30,\"ms\":100}",     // the corner
                          "{\"t\":\"dbg.touch\",\"x\":300,\"y\":120,\"ms\":100}"}) {  // beside it
    Rig q;
    settled(q);
    q.usbLine(off);
    q.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1050}");
    q.dev.takeFrame();
    TEST_ASSERT_TRUE_MESSAGE(q.px == still.px, off);  // no dip
    q.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1200}");
    TEST_ASSERT_FALSE_MESSAGE(has(q.usb.text, "\"t\":\"ev\""), q.usb.text.c_str());
    TEST_ASSERT_EQUAL_STRING("none", momentOf(q).c_str());
    TEST_ASSERT_TRUE_MESSAGE(has(q.usb.text, "\"body\":false,\"was\":\"tap\""), off);
  }
}

// Where a move starts decides, not how fast it lets go. With three agents a
// quick stroke that starts on the body is a stroke, and asks for no agent;
// the same move along the strip is a swipe, asking the Mac for the next
// agent (toward the left) or the one before, and a slow one there too. With
// one agent a swipe does nothing at all.
static void test_where_a_move_starts_decides_stroke_or_swipe() {
  const char* three = "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"pips\":\"w0w1i2\",\"watch\":0}";
  const char* one = "{\"t\":\"state\",\"base\":\"working\",\"busy\":1}";
  const char* next = "{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"next\"}\n";
  const char* prev = "{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"prev\"}\n";
  // A move along row y from x to toX over `ms`, let go, on a frozen clock
  // from 1000: what the board sent.
  const auto move = [](const char* state, int x, int y, int toX, int ms) {
    Rig r;
    r.usbLine(state);
    r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
    r.usb.text.clear();
    char line[112];
    std::snprintf(line, sizeof(line), "{\"t\":\"dbg.touch\",\"x\":%d,\"y\":%d,\"to_x\":%d,\"to_y\":%d,\"ms\":%d}", x,
                  y, toX, y, ms);
    r.usbLine(line);
    for (int t = 1020; t <= 1000 + ms + 100; t += 20) {
      std::snprintf(line, sizeof(line), "{\"t\":\"dbg.clock\",\"freeze\":%d}", t);
      r.usbLine(line);
    }
    return r.usb.text;
  };
  std::string sent = move(three, 80, 120, 240, 120);  // across the body, quickly
  TEST_ASSERT_TRUE_MESSAGE(has(sent, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"stroke\"}\n"), sent.c_str());
  TEST_ASSERT_FALSE(has(sent, "\"kind\":\"agent\""));
  sent = move(three, 240, 222, 80, 120);  // along the strip, leftward
  TEST_ASSERT_TRUE_MESSAGE(has(sent, next), sent.c_str());
  TEST_ASSERT_FALSE(has(sent, "\"kind\":\"gesture\""));
  TEST_ASSERT_FALSE(has(sent, "\"kind\":\"tap\""));
  TEST_ASSERT_TRUE(has(move(three, 80, 222, 240, 120), prev));
  TEST_ASSERT_TRUE(has(move(three, 240, 222, 80, 800), next));  // slowly
  sent = move(one, 240, 222, 80, 120);
  TEST_ASSERT_FALSE_MESSAGE(has(sent, "\"t\":\"ev\""), sent.c_str());
}

// A tap anywhere still opens the finish that names whose turn it was, off
// the body too: it's the finish's, not a poke.
static void test_a_tap_off_the_body_opens_a_finish() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1000}");
  r.usbLine("{\"t\":\"do\",\"id\":42,\"name\":\"reply_ready\",\"play\":\"now\",\"args\":{"
            "\"who\":{\"agent\":\"claude\",\"thread\":\"fix-nav\"}}}");
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":20,\"y\":30,\"ms\":100}");
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":1200}");
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"dip\",\"data\":{\"src\":\"screen\",\"on\":42}}\n"),
                           r.usb.text.c_str());
}

// A finger held still on the needs-you screen for TouchGesture::kHoldMs
// dismisses it: `ev gesture` `dismiss` once, as the hold completes, with
// the request's number (`data.attn`), and nothing on release, where a
// shorter touch is the tap that opens the thread. Nothing plays: the screen
// stays until the Mac's next state.
static void test_a_hold_on_the_needs_you_screen_dismisses_it() {
  const char* dismiss = "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"dismiss\",\"data\":{\"attn\":3}}\n";
  const char* tap = "\"kind\":\"tap\"";
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"claude\",\"project\":\"landing\",\"id\":3}}");
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":60,\"ms\":1500}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":990}");
  TEST_ASSERT_EQUAL_INT(0, count(r.usb.text, dismiss));
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":10}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, dismiss));
  for (int i = 0; i < 8; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, dismiss));
  TEST_ASSERT_EQUAL_INT(0, count(r.usb.text, tap));
  TEST_ASSERT_EQUAL_STRING("needs_you", r.screen().c_str());
  // A short touch on the screen is still a tap.
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":60,\"ms\":300}");
  for (int i = 0; i < 5; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, tap));
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, dismiss));
  // A slow stroke across the screen is no hold.
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":120,\"to_x\":200,\"to_y\":120,\"ms\":1500}");
  for (int i = 0; i < 20; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, dismiss));
}

// The hold names the request the screen showed as the finger went down: one
// that takes the screen during the hold (the first answered on the Mac) isn't
// the one dismissed, and a request with no number sends none.
static void test_a_hold_names_the_request_it_began_on() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"claude\",\"project\":\"landing\",\"id\":3}}");
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":60,\"ms\":1500}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":500}");
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"codex\",\"project\":\"api\",\"id\":4}}");
  for (int i = 0; i < 6; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, "\"did\":\"dismiss\",\"data\":{\"attn\":3}}"));
  TEST_ASSERT_EQUAL_INT(0, count(r.usb.text, "\"attn\":4"));
  Rig none;
  none.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"claude\",\"project\":\"landing\"}}");
  none.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":60,\"ms\":1500}");
  for (int i = 0; i < 11; ++i) none.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(1, count(none.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"dismiss\"}\n"));
}

// Outside needs-you a hold on the body is a tap on release, however long; a request
// that comes up under a finger already down isn't dismissed by it; and a
// touch on a needs-you screen that goes before it lifts (answered on the Mac) is
// nothing.
static void test_a_hold_off_the_needs_you_screen_is_a_tap() {
  const char* dismiss = "\"did\":\"dismiss\"";
  const char* tap = "\"kind\":\"tap\"";
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1}");
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":60,\"ms\":3000}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":500}");
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"claude\",\"project\":\"landing\",\"id\":3}}");
  for (int i = 0; i < 30; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(0, count(r.usb.text, dismiss));
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, tap));
  Rig idle;
  idle.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  idle.usbLine("{\"t\":\"dbg.touch\",\"x\":160,\"y\":100,\"ms\":2000}");
  for (int i = 0; i < 25; ++i) idle.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(0, count(idle.usb.text, dismiss));
  TEST_ASSERT_EQUAL_INT(1, count(idle.usb.text, tap));
  Rig gone;
  gone.usbLine("{\"t\":\"state\",\"base\":\"working\",\"attn\":{\"agent\":\"claude\",\"project\":\"landing\",\"id\":3}}");
  gone.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":60,\"ms\":800}");
  gone.usbLine("{\"t\":\"dbg.clock\",\"step\":500}");
  gone.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1}");
  for (int i = 0; i < 10; ++i) gone.usbLine("{\"t\":\"dbg.clock\",\"step\":100}");
  TEST_ASSERT_EQUAL_INT(0, count(gone.usb.text, dismiss));
  TEST_ASSERT_EQUAL_INT(0, count(gone.usb.text, tap));
}

// The working agent's to-do list (`todo`, done of total) is the model's,
// reported in dbg.state; with none it's null, and a broken one reads as
// none.
static void test_a_state_carries_its_to_do_count() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"todo\":{\"done\":3,\"total\":7}}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"todo\":{\"done\":3,\"total\":7}"));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"todo\":null"));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"todo\":\"3/7\"}");
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"todo\":null"));
}

// The motion sensor (dbg.imu stands in for it): laid face down, the board
// tells the Mac (`facedown`), dims and refuses every reaction but
// listening ("facedown"); turned back up, it plays its peekaboo.
static void test_face_down_is_do_not_disturb() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":-1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"facedown\"}\n"));
  r.usbLine("{\"t\":\"do\",\"id\":7,\"name\":\"react\",\"play\":\"now\",\"args\":{\"mood\":\"proud\"}}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"id\":7,\"how\":\"skipped\",\"why\":\"facedown\""));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  for (int i = 0; i < 10; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"peekaboo\"}\n"));
}

// Turned back up while the Mac was away (no `state` for 30 s), the board
// can't tell it then: it says so at the Mac's next `state`, or the Mac
// would hold every event as "face down" until the next turn-over. And
// turned face down while it was away, likewise.
static void test_the_mac_hears_which_way_up_once_its_back() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":-1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"did\":\"facedown\""));
  for (int i = 0; i < 31; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":1000}");  // the Mac goes
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  for (int i = 0; i < 10; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_FALSE(has(r.usb.text, "\"did\":\"peekaboo\""));  // nobody to tell
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"peekaboo\"}\n"));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_FALSE(has(r.usb.text, "peekaboo"));  // once

  for (int i = 0; i < 31; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":1000}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":-1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_FALSE(has(r.usb.text, "\"did\":\"facedown\""));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"facedown\"}\n"));
}

// A host greeted anew forgets face down (the Mac, on a new link), or may
// have lost it on the way: lying face down, the board says so again right
// after its hello, when the Mac relaunches and when it comes back after its
// 30 s of silence, once each, and not with hello's 60 s repeat. Face up, a
// greeting brings nothing.
static void test_face_down_is_said_again_to_a_host_greeted_anew() {
  const char* faceDown = "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"facedown\"}\n";
  Rig up;
  up.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  up.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  up.usb.text.clear();
  up.usbLine("{\"t\":\"hello\"}");
  up.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  up.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_FALSE(has(up.usb.text, "\"kind\":\"gesture\""));

  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":-1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, faceDown));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"hello\"}");  // the Mac relaunched, within 30 s
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, faceDown));
  const size_t hello = r.usb.text.find("{\"t\":\"hello\"");
  TEST_ASSERT_TRUE(hello != std::string::npos && hello < r.usb.text.find(faceDown));
  // Hello's repeat, a minute on, the Mac's state every 10 s: nothing more.
  for (int i = 0; i < 7; ++i) {
    r.usbLine("{\"t\":\"dbg.clock\",\"step\":10000}");
    r.hal.real += 10000;
    r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  }
  TEST_ASSERT_TRUE(count(r.usb.text, "{\"t\":\"hello\"") >= 2);
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, faceDown));
  // The Mac quiet past 30 s, then back on the same link: said again.
  r.usb.text.clear();
  for (int i = 0; i < 31; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":1000}"), r.hal.real += 1000;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_EQUAL_INT(1, count(r.usb.text, faceDown));
}

// A new host knows nothing of the Moments the last one queued: at its hello
// (the Mac relaunched within 30 s; its first message after 30 s of silence
// is the same greeting), each one waiting ends skipped, "new_host", and the
// one playing plays on. The host's own states drop nothing, and another
// link's host keeps its own (test_a_tools_press_drops_only_usbs_waiting_reactions).
static void test_a_new_host_finds_none_of_the_last_hosts_moments_waiting() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.look\",\"variant\":2}");
  doLine(r, 1, "react", "next", "{\"mood\":\"grumpy\",\"loops\":3}");
  clockAt(r, 100);
  doLine(r, 2, "react", "next", "{\"mood\":\"proud\",\"loops\":3}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"waiting\":[{\"id\":2,"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"why\":\"new_host\""));
  r.usb.text.clear();
  r.usbLine("{\"t\":\"hello\"}");  // the Mac relaunched
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "skipped", "new_host")));
  TEST_ASSERT_FALSE(has(r.usb.text, "{\"id\":1,"));
  std::string st = stateOf(r);
  TEST_ASSERT_TRUE_MESSAGE(has(st, "\"holder\":{\"id\":1,"), st.c_str());
  TEST_ASSERT_TRUE_MESSAGE(has(st, "\"waiting\":[]"), st.c_str());
  // The new host's own Moment waits as before, and its states drop nothing.
  doLine(r, 3, "react", "next", "{\"mood\":\"proud\",\"loops\":3}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_FALSE(has(r.usb.text, "\"why\":\"new_host\""));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"waiting\":[{\"id\":3,"));
}

// dbg.reset starts the motion sensor's readings again with the clock: a
// board that had run a minute before a scenario reads its motion as the
// simulator, which starts at 0, does.
static void test_reset_reads_motion_from_0() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.clock\",\"freeze\":60000}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  r.usbLine("{\"t\":\"dbg.reset\"}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":-1000}");
  for (int i = 0; i < 40; ++i) r.usbLine("{\"t\":\"dbg.clock\",\"step\":50}");
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"facedown\"}\n"));
}

// A word of the work stream that comes forward (`call`) plays at once over
// the agents' work and holds nothing up: it's over as it starts, its
// `ended` sent then (resting, it waited for whatever came next, and after
// a quiet minute the host gave up on it), and the next reaction plays.
// With no lanes working, or while something needs you, it's skipped
// `hidden`. dbg.state says the lanes showing and the word's style.
static void test_a_call_comes_forward_over_the_work() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  doLine(r, 1, "call", "now", "{\"a\":0,\"w\":\"make\",\"as\":\"bonk\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "skipped", "hidden")));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"calls\":[[0,3,\"grep\",\"app\"]]}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"calls\":1"));
  doLine(r, 2, "call", "now", "{\"a\":0,\"w\":\"make\",\"as\":\"bonk\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(2, "done")));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"call\":\"bonk\""));
  doLine(r, 3, "react", "next", "{\"mood\":\"happy\"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"holder\":{\"id\":3,"));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"attn\":{\"agent\":\"claude\",\"project\":\"x\",\"more\":0}}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"calls\":0"));
  TEST_ASSERT_TRUE(has(stateOf(r), "\"call\":null"));
  // The agents done (the state idle), a word may still come forward for
  // Stream::kEndMs, as a turn's end gathers its words up; not after.
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"calls\":[[0,4,\"grep\",\"app\"]]}");
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"idle\":1}");
  doLine(r, 4, "call", "now", "{\"a\":0,\"w\":\"done\",\"as\":\"gather\"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"call\":\"gather\""));
  clockAt(r, r.kit.now() + render::Stream::kEndMs);
  doLine(r, 5, "call", "now", "{\"a\":0,\"w\":\"done\",\"as\":\"gather\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(5, "skipped", "hidden")));
}

// Pins the work act on the wire and its times: `wact` is `[kind, words]`
// while the command runs and `[kind, words, "p" or "f"]` once it has ended;
// a result that comes before kActLeadMs (900 ms) waits for it, then shows
// for kActResultMs (2600 ms). dbg.state says the words showing.
static void test_a_work_act_comes_in_the_state() {
  static_assert(render::kActLeadMs == 900 && render::kActResultMs == 2600, "the Mac's WorkStream holds the same");
  Rig r;
  clockAt(r, 1000);
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"wact\":[\"tests\",\"running tests\"]}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"wact\":\"running tests\""));
  clockAt(r, 1500);
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"wact\":[\"tests\",\"pass\",\"p\"]}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"wact\":\"running tests\""));  // not before its lead is over
  clockAt(r, 1000 + render::kActLeadMs);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"wact\":\"pass\""));
  clockAt(r, 1000 + render::kActLeadMs + render::kActResultMs - 10);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"wact\":\"pass\""));
  clockAt(r, 1000 + render::kActLeadMs + render::kActResultMs);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"wact\":null"));
  // A failure's, and a kind the board doesn't know is no act.
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"wact\":[\"build\",\"fail\",\"f\"]}");
  clockAt(r, r.kit.now() + render::kActLeadMs);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"wact\":\"fail\""));
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"wact\":[\"dance\",\"dancing\"]}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"wact\":null"));
}

// A sign that came while a check failed ("Uh oh. The tests failed.") goes
// as the state's work act of that kind comes back passed, and the face it
// held with it: the top line says "tests passed" now, and the fix's own
// Moment, waiting, plays at once rather than late. A run again keeps it, and
// one that came with no failure showing stays.
static void test_a_failures_sign_goes_when_the_check_passes() {
  const char* running = "{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"wact\":[\"tests\",\"running tests\"]}";
  const char* failed = "{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"wact\":[\"tests\",\"running tests\",\"f\"]}";
  const char* passed = "{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"wact\":[\"tests\",\"running tests\",\"p\"]}";
  const char* uhOh = "{\"sign\":\"Uh oh. The tests failed.\",\"low\":true,\"mood\":\"annoyed\",\"loops\":1}";
  const char* phew = "{\"sign\":\"Phew. The tests pass!\",\"low\":true,\"xp\":7,\"mood\":\"smug\",\"loops\":2}";
  Rig r;
  clockAt(r, 1000);
  r.usbLine(running);
  clockAt(r, 2000);
  r.usbLine(failed);
  doLine(r, 1, "react", "next", uhOh);
  clockAt(r, 2500);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"sign\":\"Uh oh."));
  r.usbLine(running);
  clockAt(r, 3000);
  TEST_ASSERT_TRUE(has(stateOf(r), "\"sign\":\"Uh oh."));
  r.usbLine(passed);
  doLine(r, 2, "react", "next", phew);
  clockAt(r, 3050);
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, endedLine(1, "done")), r.usb.text.c_str());
  std::string st = stateOf(r);
  TEST_ASSERT_TRUE_MESSAGE(has(st, "\"holder\":{\"id\":2,"), st.c_str());
  TEST_ASSERT_TRUE_MESSAGE(has(st, "\"sign\":\"Phew."), st.c_str());
  TEST_ASSERT_TRUE_MESSAGE(has(st, "\"expr\":\"smug\""), st.c_str());

  Rig calm;
  clockAt(calm, 1000);
  calm.usbLine(running);
  doLine(calm, 1, "react", "next", uhOh);
  clockAt(calm, 2000);
  calm.usbLine(passed);
  clockAt(calm, 2050);
  st = stateOf(calm);
  TEST_ASSERT_TRUE_MESSAGE(has(st, "\"sign\":\"Uh oh."), st.c_str());
  TEST_ASSERT_TRUE_MESSAGE(has(st, "\"expr\":\"annoyed\""), st.c_str());

  // One that waited in the queue till the failure had left the top line
  // is still that failure's: it goes as the tests pass.
  Rig late;
  clockAt(late, 1000);
  late.usbLine(failed);
  clockAt(late, 4000);
  late.usbLine("{\"t\":\"state\",\"base\":\"working\",\"busy\":1}");
  doLine(late, 1, "react", "next", uhOh);
  clockAt(late, 4500);
  TEST_ASSERT_TRUE(has(stateOf(late), "\"sign\":\"Uh oh."));
  late.usbLine(running);
  clockAt(late, 5000);
  late.usbLine(passed);
  clockAt(late, 5050);
  st = stateOf(late);
  TEST_ASSERT_FALSE_MESSAGE(has(st, "\"sign\":\"Uh oh."), st.c_str());
}

// The way to your pointer (`ptr`): `[x, y]`, or `[x, y, 1]` at the edge
// nearest the board, each held to -10 … 10; none when missing, as an older
// Mac sends, or when it isn't two numbers at least. The new tags at the
// end of the table are read as any other.
static void test_the_pointer_and_the_newest_tags_are_read() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"ptr\":null"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"ptr\":[-4,7]}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"ptr\":[-4,7]"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"ptr\":[30,-12,1]}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"ptr\":[10,-10,1]"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"ptr\":[3]}");
  TEST_ASSERT_TRUE(has(stateOf(r), "\"ptr\":null"));
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"when\":[\"day\",\"macright\",\"scrolling\",\"typingfast\",\"music\","
            "\"scrollup\",\"oncall\",\"scrolldown\",\"macup\",\"speaking\"]}");
  TEST_ASSERT_TRUE(has(stateOf(r),
                       "\"when\":[\"day\",\"macright\",\"scrolling\",\"typingfast\",\"music\",\"scrollup\",\"oncall\",\"scrolldown\",\"macup\","
                       "\"speaking\"]"));
  static_assert(render::tagIndex("macright") == 23 && render::tagIndex("speaking") == render::kTagCount - 1,
                "the newest tags after the Mac's side, so no pack's numbering of the others moves");
}

// ---- Invites, on a face that draws them (wrapped_face.h) ---------------------

namespace {

std::unique_ptr<render::Face> invitingFace(bool draws, bool lines) {
  auto f = std::make_unique<testface::WrappedFace>();
  f->invites = draws;
  f->lines = lines;
  return f;
}

// A board whose face draws invites (or doesn't), on USB, its clock frozen
// at 0 and stepped 20 ms a tick, the Mac here and silent.
struct InviteRig {
  FakeHal hal;
  Capture usb;
  std::vector<uint8_t> px = std::vector<uint8_t>(size_t(render::kWidth) * render::kHeight);
  app::Device dev;
  linkkit::Kit kit{hal, dev, true};
  uint32_t t = 0;
  explicit InviteRig(bool draws = true, const char* mac = kIdle, bool lines = false)
      : dev(hal, px.data(), invitingFace(draws, lines)), state(mac) {
    kit.setOut(linkkit::Link::kUsb, &usb);
    line("{\"t\":\"dbg.clock\",\"freeze\":0}");
    line(state);
  }
  static constexpr const char* kIdle = "{\"t\":\"state\",\"base\":\"idle\",\"vol\":0}";
  static constexpr const char* kThree = "{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"idle\":3,\"pips\":\"i0i1i2\",\"watch\":0}";
  const char* state;  // what the Mac says every second
  void line(const char* s) {
    kit.handleLine(s, std::strlen(s), linkkit::Link::kUsb);
    kit.tick();
  }
  void line(const std::string& s) { line(s.c_str()); }
  // The clock on to `to`, a tick every 20 ms, the Mac's state every second
  // so it stays.
  void runTo(uint32_t to) {
    while (t < to) {
      t = std::min(to, t + 20);
      line("{\"t\":\"dbg.clock\",\"freeze\":" + std::to_string(t) + "}");
      if (t % 1000 == 0) line(state);
    }
  }
  void run(uint32_t ms) { runTo(t + ms); }
  void doLine(int id, const char* play, const std::string& args) {
    line("{\"t\":\"do\",\"id\":" + std::to_string(id) + ",\"name\":\"react\",\"play\":\"" + play +
         "\",\"args\":" + args + "}");
  }
  // A tap on the face, or a stroke across it, let go.
  void tap() {
    line("{\"t\":\"dbg.touch\",\"x\":160,\"y\":100,\"ms\":100}");
    run(200);
  }
  void stroke() {
    line("{\"t\":\"dbg.touch\",\"x\":100,\"y\":120,\"to_x\":220,\"to_y\":120,\"ms\":400}");
    run(500);
  }
  // A stroke that lets go still moving fast, as a finger petting does: from
  // `x` across, on the body or (x 20) beside it.
  void swipe(int x = 80) {
    line("{\"t\":\"dbg.touch\",\"x\":" + std::to_string(x) + ",\"y\":120,\"to_x\":" + std::to_string(x + 160) +
         ",\"to_y\":120,\"ms\":120}");
    run(220);
  }
  // dbg.state's invite: its stage, "null" for none.
  std::string stage() {
    usb.text.clear();
    line("{\"t\":\"dbg.state\"}");
    JsonDocument d;
    deserializeJson(d, usb.text);
    return d["invite"].isNull() ? "null" : d["invite"]["stage"].as<std::string>();
  }
  // How many touches the invite has shrugged off (`dbg.state`'s `shrugs`).
  int shrugs() {
    usb.text.clear();
    line("{\"t\":\"dbg.state\"}");
    JsonDocument d;
    deserializeJson(d, usb.text);
    return d["invite"]["shrugs"] | 0;
  }
};

// A skit's react: its take (638 ms) and its bubble (1.2 s more), then the
// invite, `pose` waiting for `touch`, to pay off with `payoff`.
std::string skitWith(const char* pose, const char* touch, const char* payoff, const char* more = "") {
  return std::string("{\"say\":{\"take\":\"word.success.done__happy\"},\"invite\":{\"skit\":\"win\",\"pose\":\"") + pose +
         "\",\"touch\":\"" + touch + "\",\"payoff\":\"" + payoff + "\",\"label\":\"tap\"" + more + "}}";
}
const std::string kPalm = skitWith("palm", "tap", "highfive", ",\"ms\":4000,\"xp\":3");
constexpr uint32_t kSaid = 638 + app::Behaviour::kBubbleReadMs;  // the take and its bubble

std::string inviteLine(const char* did, const char* touch, const char* ms = nullptr) {
  std::string s = std::string("{\"t\":\"ev\",\"kind\":\"invite\",\"did\":\"") + did +
                  "\",\"data\":{\"skit\":\"win\",\"touch\":\"" + touch + "\",\"ms\":";
  return ms ? s + ms + "}}\n" : s;
}

}  // namespace

// A face that draws invites says so in hello (`invites`); one that doesn't
// says nothing, and the Mac never sends it one.
static void test_hello_says_the_face_draws_invites() {
  InviteRig yes(true), no(false);
  TEST_ASSERT_TRUE(has(yes.usb.text, ",\"invites\":2"));  // 2: the nose, the arms up, a lift and `times`
  TEST_ASSERT_FALSE(has(no.usb.text, "\"invites\""));
  Rig plain;  // the stub face alone draws none
  plain.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  TEST_ASSERT_FALSE(has(plain.usb.text, "\"invites\""));
}

// The skit plays first; once nothing else of it plays the pose begins, and
// a tap answers it: the payoff, no poke, no `ev tap`, the invite's end and
// only then, as the payoff ends, the do's `ended`, done. It never rests.
static void test_an_invite_answered_pays_off_then_ends() {
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next", kPalm);
  r.run(kSaid - 20);
  TEST_ASSERT_EQUAL_STRING("ahead", r.stage().c_str());
  r.run(20);
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.run(500);
  r.doLine(2, "next", "{\"mood\":\"proud\"}");  // waits: the invite's reaction is busy
  r.usb.text.clear();
  r.tap();
  const std::string said = r.usb.text;
  TEST_ASSERT_TRUE_MESSAGE(has(said, inviteLine("answered", "tap")), said.c_str());
  TEST_ASSERT_FALSE_MESSAGE(has(said, "\"kind\":\"tap\""), said.c_str());
  TEST_ASSERT_FALSE(has(said, "\"kind\":\"ended\""));
  TEST_ASSERT_EQUAL_STRING("payoff", r.stage().c_str());
  TEST_ASSERT_TRUE(has(r.usb.text, "\"moment\":null"));  // no poke
  r.usb.text.clear();
  r.run(render::InviteShow::kPayoffMs);
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, endedLine(1, "done")), r.usb.text.c_str());
  TEST_ASSERT_EQUAL_STRING("null", r.stage().c_str());
}

// A line goes up over the pose, not behind it, where it would be old by its
// turn: the pose holds, and its touch still pays off. Any other reaction waits.
static void test_a_line_goes_up_over_an_invite() {
  InviteRig r(true, InviteRig::kIdle, true);
  r.runTo(1000);
  r.doLine(1, "next", kPalm);
  r.run(kSaid + 500);
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.usb.text.clear();
  r.doLine(2, "next", "{\"mood\":\"proud\",\"sign\":\"up top! that one took all day\",\"low\":true,\"loops\":1}");
  r.run(100);
  TEST_ASSERT_EQUAL(2, r.kit.queue().id);
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.tap();
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("answered", "tap")), r.usb.text.c_str());
}

// An invite with a `say`: the payoff says that take as the touch lands,
// its words in the bubble, and the `do` still ends as the payoff does. An
// id the card hasn't got says nothing.
static void test_an_invites_payoff_says_its_take() {
  const char* boom = "sentence.payoff.boom__happy";
  for (const bool known : {true, false}) {
    InviteRig r(true, "{\"t\":\"state\",\"base\":\"idle\",\"vol\":7}");
    r.runTo(1000);
    const std::string say = std::string(",\"ms\":4000,\"say\":\"") + (known ? boom : "sentence.no.such__happy") + "\"";
    r.doLine(1, "next", skitWith("palm", "tap", "highfive", say.c_str()));
    r.run(kSaid + 500);
    TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
    const size_t before = r.hal.said.size();
    r.tap();
    r.run(50);
    TEST_ASSERT_EQUAL_STRING("payoff", r.stage().c_str());
    TEST_ASSERT_EQUAL(int(before + (known ? 1 : 0)), int(r.hal.said.size()));
    if (known) TEST_ASSERT_EQUAL(voice::takeIndex(boom), r.hal.said.back().take);
    r.usb.text.clear();
    r.run(render::InviteShow::kPayoffMs);
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, endedLine(1, "done")), r.usb.text.c_str());
  }
}

// No touch: missed as the wait runs out (its `ms`, from the pose), a shrug,
// then `ended`, and the ask is held. While it's held (kHeldMs at most) a tap
// pays off late, no `ev tap`; after that a tap is a poke again.
// An ask held is taken back by a new turn, the next finished one, sleep and
// a call; while something needs you it waits unseen, and is back after.
static void test_an_invite_held_is_taken_back() {
  const uint32_t toHeld = kSaid + 4000 + render::InviteShow::kShrugMs + 1000;
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next", kPalm);
  r.run(toHeld);
  TEST_ASSERT_EQUAL_STRING("held", r.stage().c_str());
  // A reaction that is no finish leaves it.
  r.doLine(2, "now", "{\"expr\":\"happy\"}");
  r.run(3000);
  TEST_ASSERT_EQUAL_STRING("held", r.stage().c_str());
  r.line("{\"t\":\"do\",\"id\":3,\"name\":\"task_complete\",\"play\":\"now\",\"args\":{\"outcome\":\"success\"}}");
  TEST_ASSERT_EQUAL_STRING("null", r.stage().c_str());
  r.run(6000);
  r.usb.text.clear();
  r.tap();
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"invite\""));

  InviteRig n;
  n.runTo(1000);
  n.doLine(1, "next", kPalm);
  n.run(toHeld);
  n.state =
      "{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"attn\":{\"id\":7,\"agent\":\"claude\",\"project\":\"api\"}}";
  n.line(n.state);
  n.run(2000);
  TEST_ASSERT_EQUAL_STRING("held", n.stage().c_str());
  n.usb.text.clear();
  n.tap();  // not while something needs you
  TEST_ASSERT_FALSE(has(n.usb.text, "\"kind\":\"invite\""));
  n.state = InviteRig::kIdle;
  n.line(n.state);
  n.run(2000);
  n.usb.text.clear();
  n.tap();
  TEST_ASSERT_TRUE_MESSAGE(has(n.usb.text, inviteLine("late", "tap")), n.usb.text.c_str());

  for (const char* next : {"{\"t\":\"state\",\"base\":\"asleep\",\"vol\":0}",
                           "{\"t\":\"state\",\"base\":\"working\",\"vol\":0}"}) {
    InviteRig z;
    z.runTo(1000);
    z.doLine(1, "next", kPalm);
    z.run(toHeld);
    z.state = next;
    z.line(z.state);
    z.run(2000);
    TEST_ASSERT_EQUAL_STRING_MESSAGE("null", z.stage().c_str(), next);
  }
}

static void test_an_invite_missed_may_come_late() {
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next", kPalm);
  r.run(kSaid);
  r.usb.text.clear();
  r.run(4000);
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("missed", "tap", "4000")), r.usb.text.c_str());
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"ended\""));
  TEST_ASSERT_EQUAL_STRING("shrug", r.stage().c_str());
  r.usb.text.clear();
  r.run(render::InviteShow::kShrugMs);
  TEST_ASSERT_TRUE(has(r.usb.text, endedLine(1, "done")));
  TEST_ASSERT_EQUAL_STRING("held", r.stage().c_str());
  r.run(10000);
  r.usb.text.clear();
  r.tap();
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("late", "tap")), r.usb.text.c_str());
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  TEST_ASSERT_EQUAL_STRING("late", r.stage().c_str());
  r.run(render::InviteShow::kLateMs);
  TEST_ASSERT_EQUAL_STRING("null", r.stage().c_str());
  r.usb.text.clear();
  r.tap();  // one late is all
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"tap\",\"did\":\"poked\""));

  InviteRig q;
  q.runTo(1000);
  q.doLine(1, "next", kPalm);
  q.run(kSaid + 4000 + app::Behaviour::kHeldMs);
  TEST_ASSERT_EQUAL_STRING("null", q.stage().c_str());
  q.usb.text.clear();
  q.tap();
  TEST_ASSERT_TRUE(has(q.usb.text, "\"kind\":\"tap\",\"did\":\"poked\""));
  TEST_ASSERT_FALSE(has(q.usb.text, "\"kind\":\"invite\""));
}

// Needs you, face down, listening and a `now` reaction each cut the invite
// during its wait: its end `cut`, then the do's `ended` cut by that, and
// no late window after.
static void test_an_invite_is_cut_by_what_takes_the_screen() {
  struct Cause {
    const char* why;
    void (*cut)(InviteRig&);
  } causes[] = {
      {"needs_you",
       [](InviteRig& r) { r.line("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"attn\":{\"agent\":\"claude\",\"project\":\"boop\"}}"); }},
      {"facedown",
       [](InviteRig& r) {
         r.line("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":-1000}");
         for (int i = 0; i < 40; ++i) r.run(50);
       }},
      {"mic_on",
       [](InviteRig& r) {
         r.line("{\"t\":\"dbg.press\",\"ms\":800}");
         r.run(500);
       }},
      {"now", [](InviteRig& r) { r.doLine(2, "now", "{\"mood\":\"proud\"}"); }},
  };
  for (const Cause& c : causes) {
    InviteRig r;
    r.line("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
    r.runTo(2000);
    r.doLine(1, "next", kPalm);
    r.run(kSaid + 500);
    TEST_ASSERT_EQUAL_STRING_MESSAGE("pose", r.stage().c_str(), c.why);
    r.usb.text.clear();
    c.cut(r);
    const std::string said = r.usb.text;
    TEST_ASSERT_TRUE_MESSAGE(before(said, inviteLine("cut", "tap"), endedLine(1, "cut", c.why)), (c.why + said).c_str());
    TEST_ASSERT_EQUAL_STRING_MESSAGE("null", r.stage().c_str(), c.why);
  }
}

// A call coming on, or Boop falling asleep, ends the invite during its
// wait: its end `cut`, then its reaction's `ended`, done, as it played out;
// no miss, no late window after.
static void test_an_invite_ends_on_a_call_or_asleep() {
  const char* causes[] = {"{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"when\":[\"oncall\"]}",
                          "{\"t\":\"state\",\"base\":\"asleep\",\"vol\":0}"};
  for (const char* cause : causes) {
    InviteRig r;
    r.runTo(1000);
    r.doLine(1, "next", kPalm);
    r.run(kSaid + 500);
    TEST_ASSERT_EQUAL_STRING_MESSAGE("pose", r.stage().c_str(), cause);
    r.usb.text.clear();
    r.line(cause);
    r.run(100);
    const std::string said = r.usb.text;
    TEST_ASSERT_TRUE_MESSAGE(before(said, inviteLine("cut", "tap"), endedLine(1, "done")), (cause + said).c_str());
    TEST_ASSERT_EQUAL_STRING_MESSAGE("null", r.stage().c_str(), cause);
    r.usb.text.clear();
    r.run(5000);
    TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, "\"kind\":\"invite\""), cause);
  }
}

// A new turn starting (Boop back at work, from idle) ends the last turn's
// invite: up, it's cut and its reaction ends, so a Moment waiting behind it
// plays now; still waiting behind its finish, it's skipped `stale`, never
// a palm and a grin over the new turn's work.
static void test_a_new_turn_ends_the_last_turns_invite() {
  static constexpr const char* kWorking = "{\"t\":\"state\",\"base\":\"working\",\"vol\":0}";
  {
    InviteRig r;
    r.runTo(1000);
    r.doLine(1, "next", kPalm);
    r.run(kSaid + 500);
    TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
    r.doLine(2, "next", "{\"mood\":\"annoyed\",\"sign\":\"Uh oh.\",\"low\":true}");
    r.usb.text.clear();
    r.state = kWorking;
    r.line(r.state);
    r.run(100);
    const std::string said = r.usb.text;
    TEST_ASSERT_TRUE_MESSAGE(before(said, inviteLine("cut", "tap"), endedLine(1, "done")), said.c_str());
    TEST_ASSERT_EQUAL_STRING("null", r.stage().c_str());
    r.run(3000);
    TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, endedLine(2, "skipped")), r.usb.text.c_str());
  }
  {
    InviteRig r;
    r.runTo(1000);
    r.line("{\"t\":\"do\",\"id\":1,\"name\":\"task_complete\",\"play\":\"next\",\"args\":"
           "{\"outcome\":\"success\",\"who\":{\"agent\":\"claude\",\"thread\":\"docs\"}}}");
    r.line("{\"t\":\"do\",\"id\":2,\"name\":\"react\",\"play\":\"next\",\"ttl\":25000,\"args\":" + kPalm + "}");
    r.run(1500);
    r.state = kWorking;
    r.line(r.state);
    r.usb.text.clear();
    r.run(15000);
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, endedLine(2, "skipped", "stale")), r.usb.text.c_str());
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"invite\""));
    // The next turn's own finish, with its invite on it, plays it.
    r.state = InviteRig::kIdle;
    r.line(r.state);
    r.line("{\"t\":\"do\",\"id\":3,\"name\":\"task_complete\",\"play\":\"next\",\"args\":"
           "{\"outcome\":\"success\",\"who\":{\"agent\":\"claude\",\"thread\":\"docs\"},\"invite\":"
           "{\"skit\":\"win\",\"pose\":\"palm\",\"touch\":\"tap\",\"payoff\":\"highfive\",\"label\":\"tap\"}}}");
    r.run(100);
    TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, endedLine(3, "skipped")), r.usb.text.c_str());
    TEST_ASSERT_EQUAL_STRING("ahead", r.stage().c_str());
  }
}

// One end for one invite: a `now` reaction that only notes why still cuts
// it, once, and the pose is over, with no miss after and no late touch.
static void test_an_invite_ends_once() {
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next", kPalm);
  r.run(kSaid + 500);
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.usb.text.clear();
  r.doLine(2, "now", "{\"reason\":\"just because\"}");
  r.run(100);
  TEST_ASSERT_EQUAL_INT_MESSAGE(1, count(r.usb.text, "\"kind\":\"invite\""), r.usb.text.c_str());
  TEST_ASSERT_TRUE_MESSAGE(before(r.usb.text, inviteLine("cut", "tap"), endedLine(1, "cut", "now")), r.usb.text.c_str());
  TEST_ASSERT_EQUAL_STRING("null", r.stage().c_str());
  r.usb.text.clear();
  r.run(5000);
  r.tap();
  TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, "\"kind\":\"invite\""), r.usb.text.c_str());
}

// An invite's end names its skit whole, however its id escapes: 15 bytes
// that each escape to two (a control character other than NUL goes as it is),
// with the longest touch and wait.
static void test_an_invites_end_names_its_skit_whole() {
  std::string id, escaped;
  for (int i = 0; i < 15; ++i) id += '"', escaped += "\\\"";
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next",
           "{\"say\":{\"take\":\"word.success.done__happy\"},\"invite\":{\"skit\":\"" + escaped +
               "\",\"pose\":\"palm\",\"touch\":\"stroke\",\"payoff\":\"highfive\",\"ms\":30000}}");
  r.run(kSaid + 500);
  r.usb.text.clear();
  r.doLine(2, "now", "{\"mood\":\"proud\"}");
  const size_t at = r.usb.text.find("{\"t\":\"ev\",\"kind\":\"invite\"");
  TEST_ASSERT_TRUE_MESSAGE(at != std::string::npos, r.usb.text.c_str());
  JsonDocument d;
  TEST_ASSERT_FALSE(deserializeJson(d, r.usb.text.substr(at, r.usb.text.find('\n', at) - at)));
  TEST_ASSERT_EQUAL_STRING(id.c_str(), d["data"]["skit"].as<const char*>());
  TEST_ASSERT_EQUAL_STRING("stroke", d["data"]["touch"].as<const char*>());
}

// A touch of the other kind is what it is today, and the wait goes on: a
// stroke on a palm is a stroke; then a tap answers it, as `tap`.
static void test_a_touch_of_the_other_kind_passes_through() {
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next", kPalm);
  r.run(kSaid + 200);
  r.usb.text.clear();
  r.stroke();
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"stroke\"}\n"));
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"invite\""));
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.usb.text.clear();
  r.tap();
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("answered", "tap")), r.usb.text.c_str());
}

// A stroke let go fast answers a stroke's invite, in its wait and late: a
// real finger on Boop's back lifts still moving.
static void test_a_fast_stroke_answers_a_stroke() {
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next", skitWith("back", "stroke", "sigh"));
  r.run(kSaid + 200);
  r.usb.text.clear();
  r.swipe();
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("answered", "stroke")), r.usb.text.c_str());
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"gesture\""));

  InviteRig q;
  q.runTo(1000);
  q.doLine(1, "next", skitWith("back", "stroke", "sigh", ",\"ms\":4000"));
  q.run(kSaid + 4000 + render::InviteShow::kShrugMs + 1000);
  TEST_ASSERT_EQUAL_STRING("held", q.stage().c_str());
  q.usb.text.clear();
  q.swipe();
  TEST_ASSERT_TRUE_MESSAGE(has(q.usb.text, inviteLine("late", "stroke")), q.usb.text.c_str());

  // With three agents a quick stroke that starts on the body is still the
  // stroke it answers; one that starts beside it, off the body, is a swipe
  // between them, as it was, and a slow one there is still its stroke.
  for (int start : {80, 20}) {
    InviteRig p(true, InviteRig::kThree);
    p.runTo(1000);
    p.doLine(1, "next", skitWith("back", "stroke", "sigh"));
    p.run(kSaid + 200);
    p.usb.text.clear();
    p.swipe(start);
    TEST_ASSERT_EQUAL_MESSAGE(start == 80, has(p.usb.text, inviteLine("answered", "stroke")), p.usb.text.c_str());
    TEST_ASSERT_EQUAL(start == 20, has(p.usb.text, "{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"prev\"}"));
  }
  InviteRig slow(true, InviteRig::kThree);
  slow.runTo(1000);
  slow.doLine(1, "next", skitWith("back", "stroke", "sigh"));
  slow.run(kSaid + 200);
  slow.usb.text.clear();
  slow.line("{\"t\":\"dbg.touch\",\"x\":20,\"y\":120,\"to_x\":180,\"to_y\":120,\"ms\":400}");
  slow.run(500);
  TEST_ASSERT_TRUE_MESSAGE(has(slow.usb.text, inviteLine("answered", "stroke")), slow.usb.text.c_str());
}

// A tap where it asks for a stroke, a lean or a back turned, is a pat: it
// pets it as a stroke does, in its wait and late, with no poke.
static void test_a_tap_pats_where_it_asks_for_a_stroke() {
  for (const std::string& ask : {skitWith("lean", "stroke", "purr"), skitWith("back", "stroke", "sigh")}) {
    InviteRig r;
    r.runTo(1000);
    r.doLine(1, "next", ask);
    r.run(kSaid + 200);
    r.usb.text.clear();
    r.tap();
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("answered", "stroke")), r.usb.text.c_str());
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"tap\""));
  }

  InviteRig q;
  q.runTo(1000);
  q.doLine(1, "next", skitWith("back", "stroke", "sigh", ",\"ms\":4000"));
  q.run(kSaid + 4000 + render::InviteShow::kShrugMs + 1000);
  q.usb.text.clear();
  q.tap();
  TEST_ASSERT_TRUE_MESSAGE(has(q.usb.text, inviteLine("late", "stroke")), q.usb.text.c_str());
}

// The grumpy back (`times` 2) shrugs the first stroke off: no end, its pose
// again from its start and its wait with it; the second is its answer.
// Held after a miss, one stroke pays off.
static void test_an_invite_may_take_two_strokes() {
  InviteRig r;
  r.runTo(1000);
  r.doLine(1, "next", skitWith("back", "stroke", "sigh", ",\"ms\":4000,\"times\":2"));
  r.run(kSaid + 3000);
  r.usb.text.clear();
  r.stroke();
  TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, "\"kind\":\"invite\""), r.usb.text.c_str());
  TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"gesture\""));
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  TEST_ASSERT_EQUAL(1, r.shrugs());  // which the face says: a huff, and "again"
  r.run(3000);  // past the first wait's end: it started again at the stroke
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.usb.text.clear();
  r.stroke();
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("answered", "stroke")), r.usb.text.c_str());
  TEST_ASSERT_EQUAL_STRING("payoff", r.stage().c_str());

  InviteRig q;
  q.runTo(1000);
  q.doLine(1, "next", skitWith("back", "stroke", "sigh", ",\"ms\":4000,\"times\":2"));
  q.run(kSaid + 4000 + render::InviteShow::kShrugMs + 1000);
  q.usb.text.clear();
  q.stroke();
  TEST_ASSERT_TRUE_MESSAGE(has(q.usb.text, inviteLine("late", "stroke")), q.usb.text.c_str());
}

// The nose's invite takes a tap; the arms up take a lift off the desk
// (the motion sensor's pick-up), which is the invite's alone: no gesture
// goes to the Mac. A tap doesn't answer the arms up.
static void test_the_nose_takes_a_tap_and_arms_up_a_lift() {
  InviteRig n;
  n.runTo(1000);
  n.doLine(1, "next", skitWith("nose", "tap", "giggle"));
  n.run(kSaid + 500);
  n.usb.text.clear();
  n.tap();
  TEST_ASSERT_TRUE_MESSAGE(has(n.usb.text, inviteLine("answered", "tap")), n.usb.text.c_str());

  InviteRig r;
  r.line("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  r.runTo(3000);  // still on the desk
  r.doLine(1, "next", skitWith("up", "lift", "wiggle", ",\"ms\":8000"));
  r.run(kSaid + 500);
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.usb.text.clear();
  r.tap();
  TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, "\"kind\":\"invite\""), r.usb.text.c_str());
  TEST_ASSERT_EQUAL_STRING("pose", r.stage().c_str());
  r.usb.text.clear();
  r.line("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1400}");
  r.run(600);
  TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("answered", "lift")), r.usb.text.c_str());
  TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, "\"pickup\""), r.usb.text.c_str());
  TEST_ASSERT_EQUAL_STRING("payoff", r.stage().c_str());
}

// An invite with a pose, touch or payoff the board doesn't know is none,
// and so is any on a face that draws none: the skit plays and ends as it
// would with no invite, resting once its words are read.
static void test_an_invite_it_cannot_play_is_ignored() {
  const std::string unknown[] = {skitWith("wave", "tap", "highfive"), skitWith("palm", "poke", "highfive"),
                                 skitWith("palm", "tap", "dance")};
  for (const std::string& args : unknown) {
    InviteRig r;
    r.runTo(1000);
    r.doLine(1, "next", args);
    TEST_ASSERT_EQUAL_STRING_MESSAGE("null", r.stage().c_str(), args.c_str());
    r.doLine(2, "next", "{\"mood\":\"proud\"}");
    r.usb.text.clear();
    r.run(kSaid + app::Device::kReactGapMs + 40);
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, endedLine(1, "done")), args.c_str());
    TEST_ASSERT_FALSE(has(r.usb.text, "\"kind\":\"invite\""));
  }
  InviteRig none(false);
  none.runTo(1000);
  none.doLine(1, "next", kPalm);
  none.run(kSaid + 100);
  TEST_ASSERT_EQUAL_STRING("null", none.stage().c_str());
}

// The wait is held to 1 to 30 s, 4 s with none; a label is cut to 10.
static void test_an_invites_wait_is_held_in_range() {
  const struct {
    const char* ms;
    uint32_t wait;
  } cases[] = {{"", 4000}, {",\"ms\":10", 1000}, {",\"ms\":99000", 30000}, {",\"ms\":2500", 2500}};
  for (const auto& c : cases) {
    InviteRig r;
    r.runTo(1000);
    r.doLine(1, "next", skitWith("back", "stroke", "sigh", c.ms));
    r.run(kSaid);
    r.usb.text.clear();
    r.run(c.wait - 20);
    TEST_ASSERT_FALSE_MESSAGE(has(r.usb.text, "\"did\":\"missed\""), c.ms);
    r.run(20);
    TEST_ASSERT_TRUE_MESSAGE(has(r.usb.text, inviteLine("missed", "stroke", std::to_string(c.wait).c_str())), c.ms);
  }
}

// ---- The agents' drawer, on a face that has one (wrapped_face.h) -----------

namespace {

// A board whose face has a drawer, on USB, its clock frozen, with sessions
// to list.
std::unique_ptr<render::Face> wrapped(testface::WrappedFace*& face) {
  auto f = std::make_unique<testface::WrappedFace>();
  face = f.get();
  return f;
}

struct DrawerRig {
  FakeHal hal;
  Capture usb;
  std::vector<uint8_t> px = std::vector<uint8_t>(size_t(render::kWidth) * render::kHeight);
  testface::WrappedFace* face = nullptr;  // the device's
  app::Device dev{hal, px.data(), wrapped(face)};
  linkkit::Kit kit{hal, dev, true};
  uint32_t t = 0;
  static constexpr const char* kState = "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0}";
  // Three sessions; rows 30 px tall from y 40, so the second's middle is
  // at y 85.
  static constexpr const char* kListed =
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"list\":[[11,\"n\",-1,\"codex\",\"Hero "
      "copy\",\"landing\"],[12,\"w\",0,\"claude\",\"Fix the lane colours\",\"buddygotchi\"],[14,\"i\",-1,"
      "\"claude\",\"harness\",\"\"]]}";
  explicit DrawerRig(const char* state = kState) {
    kit.setOut(linkkit::Link::kUsb, &usb);
    line("{\"t\":\"dbg.clock\",\"freeze\":0}");
    line(state);
  }
  void line(const char* s) {
    kit.handleLine(s, std::strlen(s), linkkit::Link::kUsb);
    kit.tick();
  }
  // The clock on by `ms`, a tick every 20.
  void run(uint32_t ms) {
    for (uint32_t done = 0; done < ms; done += 20) {
      char step[64];
      std::snprintf(step, sizeof(step), "{\"t\":\"dbg.clock\",\"freeze\":%lu}", (unsigned long)(t += 20));
      line(step);
    }
  }
  void touch(int x, int y, int toX, int toY, int ms) {
    char s[128];
    std::snprintf(s, sizeof(s), "{\"t\":\"dbg.touch\",\"x\":%d,\"y\":%d,\"to_x\":%d,\"to_y\":%d,\"ms\":%d}", x, y,
                  toX, toY, ms);
    line(s);
  }
  // Pulled up from the strip, let go open, and the Mac's rows in.
  void pullOpen() {
    touch(160, 232, 160, 40, 320);
    run(400);
    line(kListed);
    run(app::Device::kDrawerMs + 100);
  }
  int open() {
    const size_t from = usb.text.size();
    line("{\"t\":\"dbg.state\"}");
    const size_t i = usb.text.find("\"drawer\":{\"open\":", from);
    const int at = i == std::string::npos ? -9999 : std::atoi(usb.text.c_str() + i + 17);
    usb.text.resize(from);
    return at;
  }
  int count(const char* needle) const { return ::count(usb.text, needle); }
};

constexpr const char* kOpened = "{\"t\":\"ev\",\"kind\":\"drawer\",\"did\":\"open\"}";
constexpr const char* kClosed = "{\"t\":\"ev\",\"kind\":\"drawer\",\"did\":\"closed\"}";
constexpr const char* kTapped = "\"kind\":\"tap\"";

}  // namespace

// Pins a request that comes while a finger is still pulling the drawer
// open: it shuts, and the finger, though it goes on up, pulls it no more.
static void test_a_request_under_a_pull_shuts_the_drawer_for_good() {
  DrawerRig b;
  b.touch(160, 232, 160, 72, 800);
  b.run(300);
  TEST_ASSERT_GREATER_THAN_INT(100, b.open());
  b.line("{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"attn\":{\"agent\":\"codex\","
         "\"project\":\"api\",\"id\":7}}");
  int before = b.open();
  for (int i = 0; i < 40; ++i) {
    b.run(20);
    const int now = b.open();
    TEST_ASSERT_LESS_OR_EQUAL_INT_MESSAGE(std::max(before, 0), now, "it opened again under the finger");
    before = now;
  }
  TEST_ASSERT_EQUAL_INT(0, before);
}

// Pins BOOT on the open drawer: it only shuts it. The Mac hears it closed
// and no tap, so it opens no thread.
static void test_boot_only_shuts_the_open_drawer() {
  DrawerRig b;
  b.pullOpen();
  TEST_ASSERT_EQUAL_INT(1000, b.open());
  b.usb.text.clear();
  b.line("{\"t\":\"dbg.press\",\"ms\":100}");
  b.run(200 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(1, b.count(kClosed));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  TEST_ASSERT_EQUAL_INT(0, b.open());
  b.usb.text.clear();
  b.line("{\"t\":\"dbg.press\",\"ms\":100}");  // shut, BOOT is BOOT again
  b.run(200);
  TEST_ASSERT_EQUAL_INT(1, b.count(kTapped));
}

// Pins the list's pick and pull distances: a finger must go
// kDrawerPullPx (22) up the strip to pull it, so a tap that rolls a little
// up is the tap it was, which on the strip, off the body, does nothing; on
// the open list a touch that travels as far either way is a drag, which
// lets go picking nothing, where a tap picks: that agent becomes the front
// one (`ev agent watch`), and the list shuts.
static void test_a_drawer_pick_is_a_tap_and_a_pull_goes_22_px() {
  TEST_ASSERT_EQUAL_INT(22, app::Device::kDrawerPullPx);
  DrawerRig b;
  b.touch(160, 232, 160, 211, 100);  // 21 px up the strip
  b.run(200);
  TEST_ASSERT_EQUAL_INT(0, b.count(kOpened));
  b.line("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_EQUAL_INT(1, b.count("\"body\":false,\"was\":\"tap\""));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  b.touch(160, 232, 160, 200, 100);  // 32 px: a pull
  b.run(200 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(1, b.count(kOpened));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));

  DrawerRig d;
  d.pullOpen();
  d.usb.text.clear();
  d.touch(60, 85, 260, 85, 300);  // across the second row
  d.run(400);
  TEST_ASSERT_EQUAL_INT(0, d.count("\"did\":\"watch\""));
  TEST_ASSERT_EQUAL_INT(0, d.count(kClosed));
  TEST_ASSERT_EQUAL_INT(1000, d.open());
  d.touch(160, 85, 170, 85, 100);  // a tap, a little rolled
  d.run(200);
  TEST_ASSERT_EQUAL_INT(1, d.count("{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"watch\",\"data\":{\"id\":12}}\n"
                                   "{\"t\":\"ev\",\"kind\":\"drawer\",\"did\":\"closed\"}"));
  TEST_ASSERT_EQUAL_INT(0, d.count("\"did\":\"pick\""));
  d.run(app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(0, d.open());
}

// Pins how a pull starts: once the finger has gone kDrawerPullPx the drawer
// follows it from there, so its first step is the finger's own, never those
// 22 px at once.
static void test_a_pull_starts_with_no_jump() {
  DrawerRig b;
  b.hal.touching = true, b.hal.touchX = 160;
  int before = 0;
  for (int up = 0; up <= 100; up += 2) {
    b.hal.touchY = 232 - up;
    b.run(20);
    const int now = b.open();
    TEST_ASSERT_LESS_OR_EQUAL_INT_MESSAGE(2 * 1000 / testface::WrappedFace::kTravel + 1, now - before, "it jumped");
    before = now;
  }
  TEST_ASSERT_GREATER_THAN_INT(400, before);
}

// Pins the bar (Face::barTop): a touch that starts there, under the desk,
// is decided by its first kDrawerPullPx. With three agents one that drifts
// up as it goes across is a swipe between agents, the drawer staying shut;
// one mostly up pulls the drawer as ever. A tap on an agent in the row
// makes it the front one (`ev agent watch`, the Mac's number for it); a tap
// beside them does nothing. It's never the body's, even inside its rim's
// margin, and one that starts on the body above it is the body's still.
// With one agent the row is empty: a swipe or a tap there asks for none,
// and the swipe pulls no drawer.
static void test_the_bar_decides_swipe_pull_and_taps() {
  constexpr const char* kThree =
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"pips\":\"w0w1i2\",\"pipi\":[31,32,33],"
      "\"watch\":0}";
  constexpr const char* kNext = "{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"next\"}";
  constexpr const char* kPrev = "{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"prev\"}";
  constexpr const char* kAgent = "\"kind\":\"agent\"";
  const auto watch = [](int id) {
    return "{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"watch\",\"data\":{\"id\":" + std::to_string(id) + "}}";
  };
  const int bar = testface::StubFace::kBarTop, item = testface::StubFace::kItemW;
  {
    DrawerRig b(kThree);
    b.touch(260, 230, 120, 195, 300);  // 140 px across, 35 up
    b.run(400);
    TEST_ASSERT_EQUAL_INT_MESSAGE(1, b.count(kNext), b.usb.text.c_str());
    TEST_ASSERT_EQUAL_INT(0, b.count(kOpened));
    TEST_ASSERT_EQUAL_INT(0, b.open());
    b.touch(170, 232, 150, 150, 300);  // 82 up, 20 across
    b.run(400 + app::Device::kDrawerMs);
    TEST_ASSERT_EQUAL_INT(1, b.count(kOpened));
    TEST_ASSERT_EQUAL_INT(1, b.count(kAgent));
  }
  {
    DrawerRig b(kThree);
    b.touch(item / 2, 230, item / 2, 230, 60);  // the first in the row: the second pip
    b.run(200);
    TEST_ASSERT_EQUAL_INT_MESSAGE(1, b.count(watch(32).c_str()), b.usb.text.c_str());
    b.touch(item + item / 2, 230, item + item / 2, 230, 60);
    b.run(200);
    TEST_ASSERT_EQUAL_INT(1, b.count(watch(33).c_str()));
    b.touch(2 * item + item / 2, 230, 2 * item + item / 2, 230, 60);  // past the row's agents
    b.run(200);
    TEST_ASSERT_EQUAL_INT(2, b.count(kAgent));
    TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
    TEST_ASSERT_EQUAL_INT(0, b.count(kOpened));
    b.touch(item / 2 + 10, bar + 4, item / 2 + 10, bar + 4, 60);  // in the body's rim margin
    b.run(200);
    TEST_ASSERT_EQUAL_INT(2, b.count(watch(32).c_str()));
    b.touch(80, bar + 4, 240, bar + 4, 120);  // across it, a stroke above
    b.run(300);
    TEST_ASSERT_EQUAL_INT(1, b.count(kPrev));
    TEST_ASSERT_EQUAL_INT(0, b.count("\"kind\":\"gesture\""));
    b.touch(160, bar - 12, 160, 40, 160);  // up the body, from above the bar
    b.run(400);
    TEST_ASSERT_EQUAL_INT(1, b.count("{\"t\":\"ev\",\"kind\":\"gesture\",\"did\":\"ruffle\""));
    TEST_ASSERT_EQUAL_INT(0, b.count(kOpened));
  }
  for (const char* one : {DrawerRig::kState,  // one agent at work, from an older Mac
                          "{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"vol\":0,\"pips\":\"w0\",\"pipi\":[31],"
                          "\"watch\":0,\"who\":\"claude\"}"}) {
    DrawerRig b(one);
    b.touch(260, 230, 120, 195, 300);
    b.run(400);
    b.touch(item / 2, 230, item / 2, 230, 60);
    b.run(200);
    b.touch(290, 230, 290, 230, 60);
    b.run(200);
    TEST_ASSERT_EQUAL_INT_MESSAGE(0, b.count(kAgent), one);
    TEST_ASSERT_EQUAL_INT(0, b.count(kOpened));
    TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  }
}

// Pins a swipe that starts on an agent in the row and comes back to it: it
// was a swipe, so it opens nobody.
static void test_a_swipe_that_comes_back_picks_nobody() {
  DrawerRig b(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"pips\":\"w0w1i2\",\"pipi\":[31,32,33],"
      "\"watch\":0}");
  const int x = testface::StubFace::kItemW / 2;
  const auto at = [&](int to, int ms) {
    b.hal.touching = true, b.hal.touchX = to, b.hal.touchY = 230;
    b.run(uint32_t(ms));
  };
  for (const int to : {x, x + 15, x + 30, x + 15, x}) at(to, 40);
  b.hal.touching = false, b.hal.lifted = true;
  b.run(200);
  TEST_ASSERT_EQUAL_INT_MESSAGE(0, b.count("\"did\":\"watch\""), b.usb.text.c_str());
}

// Pins what a finger is answered with before it lets go. What it presses
// (Face::press) is told on the next frame: an agent in the row, "+N", the top
// line, a card, and a row of the open list, lit as a picked one is; and none
// of it once the finger goes across. A swipe off the body moves the front
// agent's things wherever it is, not in the bar alone, and starts with no
// jump; one on the body moves none.
static void test_a_finger_is_answered_as_it_goes_down() {
  constexpr const char* kCrew =
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"pips\":\"i0w1w2\",\"pipi\":[31,32,33],"
      "\"crewn\":9,\"watch\":1,\"who\":\"claude\"}";
  const auto down = [](DrawerRig& b, int x, int y) {
    b.hal.touching = true, b.hal.touchX = x, b.hal.touchY = y;
    b.run(20);
  };
  const auto up = [](DrawerRig& b) {
    b.hal.touching = false, b.hal.lifted = true;
    b.run(500);  // past a bounce
  };
  using render::Face;
  const int item = testface::StubFace::kItemW;
  DrawerRig b(kCrew);
  const struct {
    int x, y, what;
  } presses[] = {{item / 2, 230, 0},
                 {testface::StubFace::kMoreX + 20, 230, Face::kRowMore},
                 {20, 10, Face::kRowHead},
                 {20, 100, Face::kRowNone},
                 {160, 100, Face::kRowNone}};
  for (const auto& p : presses) {
    down(b, p.x, p.y);
    TEST_ASSERT_EQUAL_INT(p.what, b.face->pressed);
    up(b);
    TEST_ASSERT_EQUAL_INT(Face::kRowNone, b.face->pressed);
    if (p.what == Face::kRowMore) b.touch(160, 10, 160, 10, 60), b.run(1000);  // shuts the list
  }
  for (const int y : {10, 100, 230}) {
    down(b, 20, y);
    int before = 0;
    for (int x = 20; x <= 100; x += 4) {
      down(b, x, y);
      TEST_ASSERT_LESS_OR_EQUAL_INT(4, b.face->swiped - before);
      before = b.face->swiped;
    }
    TEST_ASSERT_EQUAL_INT(80 - app::Device::kDrawerPullPx, before);
    TEST_ASSERT_EQUAL_INT(Face::kRowNone, b.face->pressed);
    up(b);
    TEST_ASSERT_EQUAL_INT(0, b.face->swiped);
  }
  down(b, 100, 100), down(b, 200, 100);
  TEST_ASSERT_EQUAL_INT(0, b.face->swiped);
  up(b);

  DrawerRig c(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"vol\":0,\"card\":{\"a\":1,\"k\":\"s\",\"t\":\"fixing\",\"d\":"
      "\"2 of 5\",\"at\":[1,2]}}");
  c.run(1000);
  down(c, 160, 175);
  TEST_ASSERT_EQUAL_INT(Face::kPressCard, c.face->pressed);

  DrawerRig d;
  d.pullOpen();
  down(d, 160, 85);
  TEST_ASSERT_EQUAL_INT(1, d.face->drawn->picked);
  down(d, 160, 125);  // now it scrolls or drags
  TEST_ASSERT_EQUAL_INT(-1, d.face->drawn->picked);
}

// Pins "+N" and the top line (Face::rowAt). A tap on "+N" opens the list,
// which says so as a pull's does; a tap on the top line asks the Mac to
// open the front agent's thread (`ev agent open`, its number). A touch that
// begins on the body is the body's, even on the top line's band (a lifted
// body's crown); with the list open, or no agent, the top line takes none.
static void test_more_opens_the_list_and_the_top_line_the_thread() {
  constexpr const char* kCrew =
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"pips\":\"i0w1w2\",\"pipn\":[\"api\","
      "\"\",\"site\"],\"pipi\":[31,32,33],\"crewn\":9,\"watch\":1,\"who\":\"claude\"}";
  constexpr const char* kOpen = "{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"open\",\"data\":{\"id\":32}}";
  const int more = testface::StubFace::kMoreX + 20, head = testface::StubFace::kHeadBottom / 2;
  DrawerRig b(kCrew);
  b.touch(more, 230, more, 230, 60);
  b.run(200);
  TEST_ASSERT_EQUAL_INT_MESSAGE(1, b.count(kOpened), b.usb.text.c_str());
  TEST_ASSERT_EQUAL_INT(0, b.count("\"kind\":\"agent\""));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  b.run(app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(1000, b.open());
  b.usb.text.clear();
  b.touch(20, head, 20, head, 60);  // the list is open: its tap, which shuts it
  b.run(200 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(0, b.count("\"did\":\"open\",\"data\""));
  TEST_ASSERT_EQUAL_INT(1, b.count(kClosed));
  TEST_ASSERT_EQUAL_INT(0, b.open());

  b.usb.text.clear();
  b.touch(20, head, 20, head, 60);
  b.run(200);
  TEST_ASSERT_EQUAL_INT_MESSAGE(1, b.count(kOpen), b.usb.text.c_str());
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  b.face->lifted = true;  // the crown on the top line's band: the body's
  b.touch(160, head, 160, head, 60);
  b.run(400);
  TEST_ASSERT_EQUAL_INT(1, b.count(kOpen));
  TEST_ASSERT_EQUAL_INT(1, b.count(kTapped));

  DrawerRig none("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0}");
  none.touch(20, head, 20, head, 60);
  none.run(200);
  TEST_ASSERT_EQUAL_INT(0, none.count("\"kind\":\"agent\""));
}

// Pins taps on agents the Mac gave no number (an older Mac, with no
// `pipi`, or a list row of id 0): an agent in the row, the top line and a
// row of the open list send nothing, never `{"id":0}`, which the Mac drops.
static void test_a_tap_on_an_agent_with_no_number_sends_nothing() {
  constexpr const char* kAgent = "\"kind\":\"agent\"";
  const int item = testface::StubFace::kItemW, head = testface::StubFace::kHeadBottom / 2;
  DrawerRig b(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"pips\":\"w0w1i2\",\"watch\":0,"
      "\"who\":\"claude\"}");
  b.touch(item / 2, 230, item / 2, 230, 60);  // the first in the row
  b.run(200);
  b.touch(20, head, 20, head, 60);  // the top line
  b.run(200);
  TEST_ASSERT_EQUAL_INT_MESSAGE(0, b.count(kAgent), b.usb.text.c_str());
  TEST_ASSERT_EQUAL_INT(0, b.count("\"id\":0"));

  DrawerRig d;
  d.touch(160, 232, 160, 40, 320);
  d.run(400);
  d.line(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"list\":[[11,\"n\",-1,\"codex\","
      "\"Hero copy\",\"landing\"],[0,\"w\",0,\"claude\",\"Fix the lane colours\",\"buddygotchi\"]]}");
  d.run(app::Device::kDrawerMs + 100);
  TEST_ASSERT_EQUAL_INT(1000, d.open());
  d.usb.text.clear();
  d.touch(160, 85, 160, 85, 100);  // the second row, id 0
  d.run(200);
  TEST_ASSERT_EQUAL_INT_MESSAGE(0, d.count(kAgent), d.usb.text.c_str());
}

// Pins the row while the front agent needs you: a tap anywhere above the
// bar opens its thread as ever (a tap, also on the top line), but one in
// the bar is the row's, so another agent can be picked, and a swipe there
// goes to the next.
static void test_needs_you_leaves_the_row_its_taps() {
  constexpr const char* kAsking =
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"vol\":0,\"attn\":{\"agent\":\"codex\",\"project\":"
      "\"api\",\"id\":7,\"kind\":\"plan\"},\"pips\":\"p0w1w2\",\"pipn\":[\"\",\"site\",\"docs\"],\"pipi\":[31,32,33],"
      "\"watch\":0,\"who\":\"codex\"}";
  const int item = testface::StubFace::kItemW;
  DrawerRig b(kAsking);
  b.run(1000);
  b.touch(item / 2, 230, item / 2, 230, 60);
  b.run(400);
  TEST_ASSERT_EQUAL_INT_MESSAGE(1, b.count("{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"watch\",\"data\":{\"id\":32}}"),
                                b.usb.text.c_str());
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  b.touch(260, 230, 120, 225, 300);  // a swipe along the bar
  b.run(500);
  TEST_ASSERT_EQUAL_INT(1, b.count("{\"t\":\"ev\",\"kind\":\"agent\",\"did\":\"next\"}"));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  b.touch(20, 100, 20, 100, 60);  // beside Boop: the needs-you screen's
  b.run(400);
  TEST_ASSERT_EQUAL_INT(1, b.count(kTapped));
  b.touch(20, 10, 20, 10, 60);  // the top line: the same tap, not a second open
  b.run(400);
  TEST_ASSERT_EQUAL_INT(2, b.count(kTapped));
  TEST_ASSERT_EQUAL_INT(0, b.count("\"did\":\"open\",\"data\""));
}

// Pins the list's close button (Face::listCloseAt): a tap on it shuts the
// list and picks nothing, even over a row's place.
static void test_the_lists_close_button_shuts_it() {
  DrawerRig b;
  b.pullOpen();
  TEST_ASSERT_EQUAL_INT(1000, b.open());
  b.usb.text.clear();
  b.touch(testface::WrappedFace::kCloseX + 20, 20, testface::WrappedFace::kCloseX + 20, 20, 60);
  b.run(200 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(1, b.count(kClosed));
  TEST_ASSERT_EQUAL_INT(0, b.count("\"kind\":\"agent\""));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  TEST_ASSERT_EQUAL_INT(0, b.open());
}

// Pins the state's agents as the strip carries them: kinds, names (folded,
// at most 12 bytes), the Mac's numbers, how many in all, the front one and
// what it asks, also while it needs you and with one agent; today's counts
// with none; and an older Mac's state, with none of them, as plain as ever.
static void test_the_state_carries_every_agent() {
  DrawerRig b(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":3,\"vol\":0,\"attn\":{\"agent\":\"codex\",\"project\":\"api\","
      "\"id\":7,\"kind\":\"question\"},\"pips\":\"q0w1x-d2f3a1c2\",\"pipn\":[\"\",\"site\",\"Caf\\u00e9 "
      "r\\u00e9sum\\u00e9 "
      "long\",\"docs\",7],\"pipi\":[21,22,23,24,25,26],\"crewn\":11,\"watch\":0,\"who\":\"codex\",\"list\":[[21,\"q\","
      "0,"
      "\"codex\",\"api\",\"\",\"\"],[22,\"c\",1,\"claude\",\"site\",\"\",\"editing lane.cpp\"],[23,\"d\",-1,"
      "\"claude\",\"docs\",\"\"]]}");
  b.run(100);
  const render::Strip& s = b.face->strip;
  TEST_ASSERT_NOT_NULL(s.agent);
  TEST_ASSERT_EQUAL_CHAR('q', s.attnKind);
  TEST_ASSERT_EQUAL_INT(6, s.pipCount);
  TEST_ASSERT_EQUAL_STRING("qwidfa", std::string(s.pipKind, 6).c_str());
  TEST_ASSERT_EQUAL_INT(-1, s.pipSlot[2]);
  TEST_ASSERT_EQUAL_STRING("", s.pipName[0]);
  TEST_ASSERT_EQUAL_STRING("Site", s.pipName[1]);
  TEST_ASSERT_TRUE_MESSAGE(std::strlen(s.pipName[2]) <= 12 && !std::strncmp(s.pipName[2], "Cafe", 4), s.pipName[2]);
  TEST_ASSERT_EQUAL_STRING("", s.pipName[4]);  // not a string
  TEST_ASSERT_EQUAL_STRING("", s.pipName[5]);  // past the names sent
  TEST_ASSERT_EQUAL_UINT32(21, s.pipId[0]);
  TEST_ASSERT_EQUAL_UINT32(26, s.pipId[5]);
  TEST_ASSERT_EQUAL_INT(11, s.total);
  TEST_ASSERT_EQUAL_INT(0, s.watch);
  TEST_ASSERT_EQUAL_STRING("Codex", s.who);
  TEST_ASSERT_EQUAL_INT(-1, s.todayTurns);
  // The list's rows: the kind, the status from it, what each does now.
  b.pullOpen();
  b.line(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":3,\"vol\":0,\"list\":[[21,\"q\",0,\"codex\",\"api\",\"\",\"\"],"
      "[22,\"c\",1,\"claude\",\"site\",\"\",\"editing lane.cpp\"],[23,\"d\",-1,\"claude\",\"docs\",\"\"],[24,\"z\"]]}");
  b.run(100);
  TEST_ASSERT_NOT_NULL(b.face->drawn);
  const render::Drawer& d = *b.face->drawn;
  TEST_ASSERT_EQUAL_INT(4, d.count);
  TEST_ASSERT_EQUAL_CHAR('q', d.rows[0].kind);
  TEST_ASSERT_TRUE(d.rows[0].status() == render::Drawer::Status::kNeedsYou);
  TEST_ASSERT_TRUE(d.rows[1].status() == render::Drawer::Status::kWorking);
  TEST_ASSERT_EQUAL_STRING("editing lane.cpp", d.rows[1].doing);
  TEST_ASSERT_EQUAL_CHAR('d', d.rows[2].kind);
  TEST_ASSERT_TRUE(d.rows[2].status() == render::Drawer::Status::kIdle);
  TEST_ASSERT_EQUAL_STRING("", d.rows[2].doing);
  TEST_ASSERT_EQUAL_CHAR('i', d.rows[3].kind);

  DrawerRig one(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"vol\":0,\"pips\":\"w0\",\"pipi\":[5],\"crewn\":0,"
      "\"watch\":0,\"who\":\"claude\"}");
  one.run(100);
  TEST_ASSERT_TRUE(one.face->strip.shows());
  TEST_ASSERT_EQUAL_INT(1, one.face->strip.pipCount);
  TEST_ASSERT_EQUAL_INT(1, one.face->strip.total);  // never fewer than the pips
  TEST_ASSERT_EQUAL_STRING("Claude", one.face->strip.who);
  TEST_ASSERT_EQUAL_CHAR(0, one.face->strip.attnKind);

  DrawerRig older(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"vol\":0,\"pips\":\"w0a1\",\"watch\":1,\"who\":\"api\","
      "\"pill\":[0,\"api finished\"]}");
  older.run(100);
  const render::Strip& o = older.face->strip;
  TEST_ASSERT_EQUAL_INT(2, o.pipCount);
  TEST_ASSERT_EQUAL_INT(2, o.total);
  TEST_ASSERT_EQUAL_STRING("", o.pipName[0]);
  TEST_ASSERT_EQUAL_UINT32(0, o.pipId[1]);

  DrawerRig today("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"today\":[3,45]}");
  today.run(100);
  TEST_ASSERT_TRUE(today.face->strip.shows());
  TEST_ASSERT_EQUAL_INT(0, today.face->strip.pipCount);
  TEST_ASSERT_EQUAL_INT(3, today.face->strip.todayTurns);
  TEST_ASSERT_EQUAL_INT(45, today.face->strip.todayXp);
  DrawerRig bare("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"today\":[3]}");
  bare.run(100);
  TEST_ASSERT_FALSE(bare.face->strip.shows());
  TEST_ASSERT_EQUAL_INT(-1, bare.face->strip.todayTurns);
}

// Pins the card's touches (kCardSwipePx, 28): a finger across the card asks
// the Mac for the next card (leftwards) or the one before, a tap or a short
// roll asks it to open the card, and neither is a tap or a stroke on Boop. A
// touch off the card is Boop's as ever, and with no card, or under a
// needs-you screen, there's no card to touch.
static void test_a_swipe_across_the_card_asks_for_the_next_and_a_tap_opens_it() {
  TEST_ASSERT_EQUAL_INT(28, app::Device::kCardSwipePx);
  static constexpr const char* kCarded =
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"vol\":0,\"card\":{\"a\":1,\"k\":\"s\",\"t\":\"fixing the "
      "overflow\",\"d\":\"2 of 5\",\"at\":[1,2]}}";
  const auto ev = [](const char* did) {
    return std::string("{\"t\":\"ev\",\"kind\":\"card\",\"did\":\"") + did + "\"}";
  };
  DrawerRig b(kCarded);
  b.run(1000);
  b.touch(250, 175, 190, 177, 150);  // leftwards
  b.run(300);
  TEST_ASSERT_EQUAL_INT(1, b.count(ev("next").c_str()));
  b.touch(100, 175, 200, 180, 150);
  b.run(500);  // past a bounce
  TEST_ASSERT_EQUAL_INT(1, b.count(ev("prev").c_str()));
  b.touch(160, 175, 180, 175, 100);  // a tap, a little rolled
  b.run(300);
  TEST_ASSERT_EQUAL_INT(1, b.count(ev("open").c_str()));
  b.run(200);  // past a bounce
  // Its x, or a swipe down it, puts it away; its x is where the finger began.
  b.touch(280, 160, 280, 160, 80);
  b.run(500);
  TEST_ASSERT_EQUAL_INT(1, b.count(ev("close").c_str()));
  b.touch(160, 160, 165, 205, 150);
  b.run(500);
  TEST_ASSERT_EQUAL_INT(2, b.count(ev("close").c_str()));
  b.touch(280, 160, 200, 162, 150);  // across it, from its x: the next card
  b.run(500);
  TEST_ASSERT_EQUAL_INT(2, b.count(ev("next").c_str()));
  TEST_ASSERT_EQUAL_INT(1, b.count(ev("open").c_str()));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  TEST_ASSERT_EQUAL_INT(0, b.count("\"kind\":\"gesture\""));
  b.touch(160, 80, 160, 80, 80);  // on Boop, above the card
  b.run(300);
  TEST_ASSERT_EQUAL_INT(1, b.count(kTapped));
  TEST_ASSERT_EQUAL_INT(6, b.count("\"kind\":\"card\""));

  // The card gone from the state: its place is Boop's again.
  b.line(DrawerRig::kState);
  b.run(200);
  b.touch(160, 175, 160, 175, 80);
  b.run(300);
  TEST_ASSERT_EQUAL_INT(6, b.count("\"kind\":\"card\""));
  TEST_ASSERT_EQUAL_INT(2, b.count(kTapped));

  // Under something that needs you, no card shows, so none is touched.
  DrawerRig n("{\"t\":\"state\",\"base\":\"working\",\"busy\":1,\"vol\":0,\"attn\":{\"id\":7,\"agent\":\"codex\","
              "\"project\":\"api\",\"kind\":\"approve\"},\"card\":{\"a\":0,\"k\":\"s\",\"t\":\"fixing\",\"at\":[1,1]}}");
  n.run(1000);
  n.touch(160, 175, 160, 175, 80);
  n.run(300);
  TEST_ASSERT_EQUAL_INT(0, n.count("\"kind\":\"card\""));
}

// Pins what a pick opens: the session under the finger as it went down,
// though a state reorders the rows before it lets go; and nothing when the
// drawer shut under the finger (the Mac's listening).
static void test_a_pick_is_the_row_the_finger_went_down_on() {
  DrawerRig b;
  b.pullOpen();
  b.usb.text.clear();
  b.touch(160, 85, 160, 85, 200);
  b.run(100);
  b.line(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"list\":[[12,\"w\",0,\"claude\",\"Fix "
      "the lane colours\",\"buddygotchi\"],[11,\"n\",-1,\"codex\",\"Hero copy\",\"landing\"],[14,\"i\",-1,"
      "\"claude\",\"harness\",\"\"]]}");
  b.run(200);
  TEST_ASSERT_EQUAL_INT(1, b.count("\"did\":\"watch\",\"data\":{\"id\":12}}"));
  TEST_ASSERT_EQUAL_INT(0, b.count("\"id\":11}"));

  DrawerRig l;
  l.pullOpen();
  l.usb.text.clear();
  l.touch(160, 85, 160, 85, 200);
  l.run(100);
  l.line("{\"t\":\"do\",\"name\":\"listening\",\"play\":\"now\"}");
  l.run(200 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(0, l.count("\"did\":\"watch\""));
  TEST_ASSERT_EQUAL_INT(1, l.count(kClosed));
  TEST_ASSERT_EQUAL_INT(0, l.open());
}

// Pins what shuts the drawer by itself: a new needs-you, so its screen
// shows and a hold can dismiss it (one already showing as it was pulled
// open doesn't); the Mac going (no app), whose rows it can't trust, long
// before its own kDrawerShutMs; and a finger on it then sends nothing.
// With no sessions at all a finger up the strip opens no empty drawer.
static void test_needs_you_and_no_app_shut_the_drawer() {
  const char* attn =
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"attn\":{\"agent\":\"codex\","
      "\"project\":\"landing\",\"id\":7}}";
  DrawerRig b;
  b.pullOpen();
  b.usb.text.clear();
  b.touch(160, 85, 160, 85, 400);  // a finger on a row as it comes
  b.run(100);
  b.line(attn);
  b.run(400 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(1, b.count(kClosed));
  TEST_ASSERT_EQUAL_INT(0, b.count("\"did\":\"watch\""));
  TEST_ASSERT_EQUAL_INT(0, b.count(kTapped));
  TEST_ASSERT_EQUAL_INT(0, b.open());
  b.usb.text.clear();
  b.touch(160, 232, 160, 40, 320);  // over the request already showing
  b.run(400);
  b.line(
      "{\"t\":\"state\",\"base\":\"working\",\"busy\":2,\"idle\":1,\"vol\":0,\"attn\":{\"agent\":\"codex\","
      "\"project\":\"landing\",\"id\":7},\"list\":[[11,\"n\",-1,\"codex\",\"Hero copy\",\"landing\"]]}");
  b.run(app::Device::kDrawerMs + 100);
  b.line(attn);
  b.run(1000);
  TEST_ASSERT_EQUAL_INT(1000, b.open());

  DrawerRig gone;
  gone.run(20000);  // the Mac's last state 20 s ago
  gone.touch(160, 232, 160, 40, 320);
  gone.run(400 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(1000, gone.open());
  gone.usb.text.clear();
  gone.run(app::Behaviour::kNoAppMs - gone.t + 100);  // 10 s on: no app, 5 s before its own shut
  TEST_ASSERT_EQUAL_INT(1, gone.count(kClosed));
  gone.run(app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(0, gone.open());

  DrawerRig none("{\"t\":\"state\",\"base\":\"asleep\",\"vol\":0}");
  none.touch(160, 232, 160, 40, 320);
  none.run(400 + app::Device::kDrawerMs);
  TEST_ASSERT_EQUAL_INT(0, none.count(kOpened));
  TEST_ASSERT_EQUAL_INT(0, none.open());
}

// Pins do not disturb for the face's sounds: laid face down, the sounds
// playing stop and no more are sent, however its design goes on.
static void test_face_down_silences_the_faces_sounds() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"happy\",\"vol\":4}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  runClock(r, 0, 3000);
  TEST_ASSERT_TRUE(r.hal.effects.size() > 0);
  const int stops = r.hal.effectStops;
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":-1000}");
  runClock(r, 3010, 4500);
  TEST_ASSERT_TRUE(has(r.usb.text, "\"did\":\"facedown\""));
  TEST_ASSERT_TRUE(r.hal.effectStops > stops);
  const size_t sent = r.hal.effects.size();
  r.usbLine("{\"t\":\"state\",\"base\":\"working\",\"mood\":\"happy\",\"vol\":4}");
  runClock(r, 4510, 12000);
  TEST_ASSERT_EQUAL(int(sent), int(r.hal.effects.size()));
}

// Pins the volume before the Mac speaks: 0, so a board that restarts with
// the Mac asleep makes no sound the owner had turned off.
static void test_silent_until_the_first_state() {
  Rig r;
  r.usbLine("{\"t\":\"dbg.state\"}");
  TEST_ASSERT_TRUE(has(r.usb.text, "\"vol\":0,"));
  runClock(r, 0, 5000);
  TEST_ASSERT_EQUAL(0, int(r.hal.effects.size()));
}

// Pins a firm tap against the motion sensor: the board's jolt as a finger
// presses is no thump (no startle), and the same jolt with no finger is.
static void test_a_firm_tap_doesnt_startle() {
  Rig r;
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\"}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  runClock(r, 0, 2500);
  r.usbLine("{\"t\":\"dbg.touch\",\"x\":60,\"y\":60,\"ms\":60}");
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1500}");
  runClock(r, 2510, 2550);
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  runClock(r, 2560, 5000);
  TEST_ASSERT_FALSE(has(r.usb.text, "\"did\":\"startle\""));
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1500}");
  runClock(r, 5010, 5050);
  r.usbLine("{\"t\":\"dbg.imu\",\"ax\":0,\"ay\":0,\"az\":1000}");
  runClock(r, 5060, 5300);
  TEST_ASSERT_TRUE(has(r.usb.text, "\"did\":\"startle\""));
}

// A show's picture comes as a blob (linkkit/SPEC.md §3): the device keeps
// it, and the card the face is told of carries it while the state's show
// names that blob; another blob's name, or none, gives the headline alone.
static void test_a_shows_picture_comes_as_a_blob() {
  Rig r;
  // One row of the lane's colour, then none: 420 + 420 * 189 pixels.
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"show\":{\"i\":1,\"h\":\"tests pass\",\"a\":0,\"g\":\"claude\"}}");
  render::CardShow c = r.dev.cardShow(r.kit.now());
  TEST_ASSERT_EQUAL('s', c.pic);
  TEST_ASSERT_EQUAL_STRING("Tests pass", c.headline);
  TEST_ASSERT_NULL(c.picture);
  // A row of 420 of colour 6, then 79380 of none: runs of 271 each.
  std::vector<uint8_t> bytes;
  for (int n = 420; n > 0; n -= 271) bytes.push_back(0x6F), bytes.push_back(uint8_t(std::min(n, 271) - 16));
  for (int n = 420 * 189; n > 0; n -= 271) {
    const int k = std::min(n, 271);
    if (k >= 16) bytes.push_back(0x0F), bytes.push_back(uint8_t(k - 16));
    else bytes.push_back(uint8_t(k - 1));
  }
  // The bytes in base64, in parts of up to 324 bytes, as the Mac sends them.
  static const char* b64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  auto encode = [&](size_t from, size_t to) {
    std::string d;
    for (size_t i = from; i < to; i += 3) {
      uint32_t v = uint32_t(bytes[i]) << 16 | (i + 1 < to ? bytes[i + 1] << 8 : 0) | (i + 2 < to ? bytes[i + 2] : 0);
      d += b64[v >> 18 & 63], d += b64[v >> 12 & 63];
      d += i + 1 < to ? b64[v >> 6 & 63] : '=';
      d += i + 2 < to ? b64[v & 63] : '=';
    }
    return d;
  };
  const size_t of = (bytes.size() + 323) / 324;
  for (size_t n = 0; n < of; ++n) {
    char line[600];
    const std::string d = encode(n * 324, std::min(bytes.size(), (n + 1) * 324));
    if (n == 0)
      std::snprintf(line, sizeof(line), "{\"t\":\"blob\",\"id\":7,\"n\":0,\"of\":%u,\"size\":%u,\"d\":\"%s\"}", unsigned(of),
                    unsigned(bytes.size()), d.c_str());
    else
      std::snprintf(line, sizeof(line), "{\"t\":\"blob\",\"id\":7,\"n\":%u,\"of\":%u,\"d\":\"%s\"}", unsigned(n), unsigned(of), d.c_str());
    TEST_ASSERT_TRUE(std::strlen(line) <= linkkit::kMaxLine);
    r.usbLine(line);
  }
  TEST_ASSERT_TRUE(has(r.usb.text, "{\"t\":\"ev\",\"kind\":\"blob\",\"data\":{\"id\":7,"));
  TEST_ASSERT_NULL(r.dev.cardShow(r.kit.now()).picture);  // the state doesn't name it yet
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"show\":{\"i\":1,\"h\":\"tests pass\",\"a\":0,\"g\":\"claude\",\"b\":7}}");
  c = r.dev.cardShow(r.kit.now());
  TEST_ASSERT_NOT_NULL(c.picture);
  TEST_ASSERT_EQUAL(int(bytes.size()), int(c.pictureBytes));
  int lit = 0;
  TEST_ASSERT_TRUE(render::forEachShowRun(c.picture, c.pictureBytes, 420, 190, [&](int, int y, int n, int colour) {
    TEST_ASSERT_EQUAL(0, y);
    TEST_ASSERT_EQUAL(render::kShowLane, colour);
    lit += n;
  }));
  TEST_ASSERT_EQUAL(420, lit);
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0,\"show\":{\"i\":2,\"h\":\"next\",\"a\":0,\"g\":\"claude\",\"b\":8}}");
  TEST_ASSERT_NULL(r.dev.cardShow(r.kit.now()).picture);
  r.usbLine("{\"t\":\"state\",\"base\":\"idle\",\"vol\":0}");
  TEST_ASSERT_EQUAL(0, r.dev.cardShow(r.kit.now()).pic);
}

// The Mac's messages for a Moment, as its own tests write them
// (internal/app/Tests/examples/board-messages.jsonl, BoardMessageTests). The
// board reads every field in them: with any one left out it hears something
// else. A field the Mac adds or renames, and the board doesn't read, fails.
namespace app {
struct ReactionReader {
  static ReactionIn read(Device& d, const linkkit::Do& c) { return d.parse(c, 0); }
};
}  // namespace app

namespace {

// Shows what the board reads of a finish's `variant`, which only its pick of a
// design hears.
struct PickingFace : testface::StubFace {
  mutable int wanted = 0;
  uint8_t pick(render::SceneState, render::Mood, int w, render::Outcome, linkkit::Rng&, int) const override {
    return wanted = w, 0;
  }
  bool holdsUpFinish() const override { return true; }
  bool drawsInvites() const override { return true; }
};

struct MessageRig {
  FakeHal hal;
  std::vector<uint8_t> px = std::vector<uint8_t>(size_t(render::kWidth) * render::kHeight);
  PickingFace* face = new PickingFace();
  app::Device dev{hal, px.data(), std::unique_ptr<render::Face>(face)};
  linkkit::Kit kit{hal, dev, true};

  // All the board hears of `args`, as text.
  std::string heard(const char* name, JsonObjectConst args) {
    const char* const* names = nullptr;
    linkkit::Do c;
    const int n = dev.does(names);
    for (int i = 0; i < n; ++i)
      if (!std::strcmp(names[i], name)) c.what = uint8_t(i), c.name = names[i];
    TEST_ASSERT_EQUAL_STRING(name, c.name);
    c.args = args;
    face->wanted = 0;
    const app::ReactionIn m = app::ReactionReader::read(dev, c);
    const app::InviteIn& v = m.invite;
    char out[900];
    std::snprintf(
        out, sizeof(out),
        "face %d %d x%d outcome %d wanted %d row %d said %d %d %d attn %u sign '%s' low %d %d gold '%s' %d xp %d "
        "greeting %d reason '%s' reply '%s' clip '%s' drawer %d who '%s' '%s' invite '%s' %d %d %d x%d '%s' %u xp %d "
        "%d",
        m.expr, int(m.mood), m.loops, int(m.outcome), face->wanted, m.inRow, m.said, m.take >= 0, m.then >= 0,
        unsigned(m.attnId), m.sign, m.low, m.after, m.gold, int(m.goldMark), m.xp, m.greeting, m.reason, m.reply, m.clip,
        m.showDrawer, m.whoAgent ? m.whoAgent : "", m.whoThread ? m.whoThread : "", v.skit, int(v.pose), int(v.touch),
        int(v.payoff), v.times, v.label, unsigned(v.waitMs), v.xp, v.say >= 0);
    return out;
  }
};

// Leaves out each field of `o`, a part of `args`, in turn.
int leaveOutEach(MessageRig& r, const char* name, JsonObject args, JsonObject o, const std::string& whole,
                 const std::string& at) {
  std::vector<std::string> keys;
  for (JsonPair p : o) keys.push_back(p.key().c_str());
  int fields = 0;
  for (const std::string& k : keys) {
    // Played at once, before a reaction is read (Device::onDo): the
    // reminder's own tests have it.
    if (k == "ring") continue;
    const std::string path = at + k;
    JsonDocument kept;
    kept.set(o[k]);
    if (o[k].is<JsonObject>()) fields += leaveOutEach(r, name, args, o[k].as<JsonObject>(), whole, path + ".");
    o.remove(k);
    const std::string without = r.heard(name, args);
    TEST_ASSERT_TRUE_MESSAGE(without != whole, (std::string(name) + ": the board doesn't read " + path).c_str());
    o[k] = kept;
    ++fields;
  }
  return fields;
}

}  // namespace

static void test_the_board_reads_every_field_the_mac_sends() {
  std::string here = __FILE__;  // staged under <repo>/.character-build/
  std::ifstream file(here.substr(0, here.rfind("/.character-build/")) +
                     "/internal/app/Tests/examples/board-messages.jsonl");
  TEST_ASSERT_TRUE_MESSAGE(file.good(), "no board-messages.jsonl");
  MessageRig r;
  int messages = 0, fields = 0;
  for (std::string line; std::getline(file, line); ++messages) {
    JsonDocument doc;
    TEST_ASSERT_FALSE_MESSAGE(deserializeJson(doc, line), line.c_str());
    const std::string name = doc["sent"]["name"].as<const char*>();
    JsonObject args = doc["sent"]["args"];
    const std::string whole = r.heard(name.c_str(), args);
    TEST_ASSERT_EQUAL_STRING(whole.c_str(), r.heard(name.c_str(), args).c_str());
    fields += leaveOutEach(r, name.c_str(), args, args, whole, "");
  }
  TEST_ASSERT_GREATER_THAN(5, messages);
  TEST_ASSERT_GREATER_THAN(30, fields);
}

int main() {
  UNITY_BEGIN();
  if (!voicefile::open()) return std::puts("no voice file: characters/boop/voice/voice.bin"), 1;
  RUN_TEST(test_the_face_plays_its_designs_sounds);
  RUN_TEST(test_a_call_comes_forward_over_the_work);
  RUN_TEST(test_a_work_act_comes_in_the_state);
  RUN_TEST(test_a_failures_sign_goes_when_the_check_passes);
  RUN_TEST(test_the_pointer_and_the_newest_tags_are_read);
  RUN_TEST(test_boot_only_shuts_the_open_drawer);
  RUN_TEST(test_a_request_under_a_pull_shuts_the_drawer_for_good);
  RUN_TEST(test_a_drawer_pick_is_a_tap_and_a_pull_goes_22_px);
  RUN_TEST(test_a_pull_starts_with_no_jump);
  RUN_TEST(test_the_bar_decides_swipe_pull_and_taps);
  RUN_TEST(test_a_swipe_that_comes_back_picks_nobody);
  RUN_TEST(test_a_finger_is_answered_as_it_goes_down);
  RUN_TEST(test_more_opens_the_list_and_the_top_line_the_thread);
  RUN_TEST(test_a_tap_on_an_agent_with_no_number_sends_nothing);
  RUN_TEST(test_needs_you_leaves_the_row_its_taps);
  RUN_TEST(test_the_lists_close_button_shuts_it);
  RUN_TEST(test_the_state_carries_every_agent);
  RUN_TEST(test_a_swipe_across_the_card_asks_for_the_next_and_a_tap_opens_it);
  RUN_TEST(test_a_pick_is_the_row_the_finger_went_down_on);
  RUN_TEST(test_needs_you_and_no_app_shut_the_drawer);
  RUN_TEST(test_face_down_silences_the_faces_sounds);
  RUN_TEST(test_silent_until_the_first_state);
  RUN_TEST(test_a_firm_tap_doesnt_startle);
  RUN_TEST(test_the_sounds_follow_every_design);
  RUN_TEST(test_a_state_carries_what_the_agents_do);
  RUN_TEST(test_a_state_carries_its_tags_and_counts);
  RUN_TEST(test_a_state_carries_its_to_do_count);
  RUN_TEST(test_a_hold_on_the_needs_you_screen_dismisses_it);
  RUN_TEST(test_a_hold_names_the_request_it_began_on);
  RUN_TEST(test_a_hold_off_the_needs_you_screen_is_a_tap);
  RUN_TEST(test_a_tap_says_where_it_came_from);
  RUN_TEST(test_a_stroke_is_a_gesture);
  RUN_TEST(test_a_fast_stroke_on_the_body_is_a_stroke);
  RUN_TEST(test_where_a_move_starts_decides_stroke_or_swipe);
  RUN_TEST(test_a_tap_off_the_body_opens_a_finish);
  RUN_TEST(test_face_down_is_do_not_disturb);
  RUN_TEST(test_the_mac_hears_which_way_up_once_its_back);
  RUN_TEST(test_face_down_is_said_again_to_a_host_greeted_anew);
  RUN_TEST(test_a_new_host_finds_none_of_the_last_hosts_moments_waiting);
  RUN_TEST(test_reset_reads_motion_from_0);
  RUN_TEST(test_reactions_read_their_facts);
  RUN_TEST(test_only_the_reply_ends_the_macs_listening);
  RUN_TEST(test_a_finishs_say_starts_at_its_voice_window);
  RUN_TEST(test_taps_in_a_row_poke_then_spam);
  RUN_TEST(test_needs_you_plays_its_ding_and_asleep_is_quiet);
  RUN_TEST(test_a_test_pattern_is_silent);
  RUN_TEST(test_a_native_face_has_a_canvas_only_for_the_pattern);
  RUN_TEST(test_ping_reports_version_and_link);
  RUN_TEST(test_debug_is_ignored_over_ble);
  RUN_TEST(test_the_touch_map_is_the_whole_panels);
  RUN_TEST(test_hello_on_the_first_message_and_every_minute);
  RUN_TEST(test_hello_again_when_the_voice_file_changes);
  RUN_TEST(test_usb_hello_when_the_mac_first_speaks);
  RUN_TEST(test_a_quiet_link_is_dropped_after_30_s);
  RUN_TEST(test_input_reaches_every_live_link);
  RUN_TEST(test_injected_input_stays_on_usb);
  RUN_TEST(test_pattern_until_next_state);
  RUN_TEST(test_injected_tap_reaches_the_mac);
  RUN_TEST(test_a_physical_hold_is_push_to_talk);
  RUN_TEST(test_the_macs_listening_and_the_empty_reaction);
  RUN_TEST(test_a_flickering_touch_is_one_tap);
  RUN_TEST(test_a_press_that_bounces_is_one_poke);
  RUN_TEST(test_a_lift_the_panel_reports_taps_at_once);
  RUN_TEST(test_a_tap_on_a_named_finish_carries_its_id);
  RUN_TEST(test_the_nose_on_a_named_finish_is_a_tap);
  RUN_TEST(test_a_touch_felt_in_another_window_plays_here_once);
  RUN_TEST(test_a_brief_touch_on_a_finish_is_a_tap);
  RUN_TEST(test_a_reaction_carries_its_expression);
  RUN_TEST(test_a_touch_ends_while_the_clock_is_frozen);
  RUN_TEST(test_a_frozen_clock_runs_again_after_60s_without_debug);
  RUN_TEST(test_shot_is_header_then_base64);
  RUN_TEST(test_the_clock_can_go_back_mid_animation);
  RUN_TEST(test_light_holds_the_backlight_until_the_next_state);
  RUN_TEST(test_motion_redraws_at_most_every_16ms);
  RUN_TEST(test_a_still_picture_isnt_redrawn);
  RUN_TEST(test_repeated_states_dont_redraw_the_picture);
  RUN_TEST(test_the_redraw_cap_doesnt_delay_a_press);
  RUN_TEST(test_needs_you_shows_and_alerts_once);
  RUN_TEST(test_no_app_after_30s_of_silence);
  RUN_TEST(test_power_on_shows_no_app_until_a_state);
  RUN_TEST(test_reaction_plays_then_ends_and_a_new_one_replaces_it);
  RUN_TEST(test_alone_nothing_is_emitted_as_if_the_mac_heard);
  RUN_TEST(test_a_reaction_with_nothing_to_play_is_ignored);
  RUN_TEST(test_only_a_tap_on_the_body_pokes);
  RUN_TEST(test_reset_forgets_the_mac_and_freezes_at_0);
  RUN_TEST(test_say_reaches_the_player);
  RUN_TEST(test_a_say_on_its_own_plays);
  RUN_TEST(test_a_face_on_its_own_plays_and_ends);
  RUN_TEST(test_mute_and_needs_you_keep_it_silent);
  RUN_TEST(test_needs_you_hushes_a_say_for_its_alert);
  RUN_TEST(test_a_reminder_rings_once_without_restarting_the_request);
  RUN_TEST(test_a_reminder_is_strictly_scoped_and_immediate);
  RUN_TEST(test_a_nudge_belongs_to_one_live_request);
  RUN_TEST(test_a_nudge_never_answers_the_mic_or_bypasses_silence);
  RUN_TEST(test_a_nudge_only_accepts_one_take_and_a_positive_request_number);
  RUN_TEST(test_state_carries_the_mood);
  RUN_TEST(test_messages_over_512_bytes_are_dropped);
  RUN_TEST(test_volume_is_held_in_range);
  RUN_TEST(test_a_reaction_with_an_id_is_answered_when_it_ends);
  RUN_TEST(test_a_reaction_waits_for_the_say_before_it);
  RUN_TEST(test_the_next_reaction_waits_half_a_second_after_a_bubble);
  RUN_TEST(test_a_finish_plays_until_it_ends);
  RUN_TEST(test_a_reaction_holds_up_its_sign);
  RUN_TEST(test_a_notice_plays_through);
  RUN_TEST(test_a_rules_reaction_never_cuts_a_say);
  RUN_TEST(test_refused_reactions_say_why);
  RUN_TEST(test_an_older_macs_starting_is_skipped_unknown);
  RUN_TEST(test_the_mic_drops_the_reactions_waiting);
  RUN_TEST(test_a_tools_press_drops_only_usbs_waiting_reactions);
  RUN_TEST(test_a_tap_cuts_the_holders_animation);
  RUN_TEST(test_a_new_launchs_reaction_is_its_own);
  RUN_TEST(test_latency_follows_each_event_to_its_frame);
  RUN_TEST(test_dbg_latency_times_inputs_and_messages);
  RUN_TEST(test_a_shows_picture_comes_as_a_blob);
  RUN_TEST(test_hello_says_the_face_draws_invites);
  RUN_TEST(test_an_invite_answered_pays_off_then_ends);
  RUN_TEST(test_a_line_goes_up_over_an_invite);
  RUN_TEST(test_an_invites_payoff_says_its_take);
  RUN_TEST(test_an_invite_missed_may_come_late);
  RUN_TEST(test_an_invite_held_is_taken_back);
  RUN_TEST(test_an_invite_is_cut_by_what_takes_the_screen);
  RUN_TEST(test_an_invite_ends_on_a_call_or_asleep);
  RUN_TEST(test_a_new_turn_ends_the_last_turns_invite);
  RUN_TEST(test_an_invite_ends_once);
  RUN_TEST(test_an_invites_end_names_its_skit_whole);
  RUN_TEST(test_a_fast_stroke_answers_a_stroke);
  RUN_TEST(test_a_tap_pats_where_it_asks_for_a_stroke);
  RUN_TEST(test_a_touch_of_the_other_kind_passes_through);
  RUN_TEST(test_an_invite_may_take_two_strokes);
  RUN_TEST(test_the_nose_takes_a_tap_and_arms_up_a_lift);
  RUN_TEST(test_an_invite_it_cannot_play_is_ignored);
  RUN_TEST(test_an_invites_wait_is_held_in_range);
  RUN_TEST(test_the_macs_speech_plays_as_it_comes);
  RUN_TEST(test_the_board_reads_every_field_the_mac_sends);
  return UNITY_END();
}
