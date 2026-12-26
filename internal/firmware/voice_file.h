// The voice file read from disk, for the simulator and the
// firmware's tests, which have no SD card: the character pack's
// voice/voice.bin (characters/CHARACTER.md §8).
#pragma once
#include <cstdio>
#include <fstream>
#include <string>

#include "voice/player.h"

namespace voicefile {

struct FileSource : voice::Source {
  std::FILE* f = nullptr;
  bool read(uint32_t at, void* buf, uint32_t n) override {
    return f && !std::fseek(f, long(at), SEEK_SET) && std::fread(buf, 1, n, f) == n;
  }
};

// Boop's pack's voice file, found from this file's own path.
inline FileSource& source() {
  static FileSource src;
  if (!src.f) {
    std::string here = __FILE__;  // <repo>/internal/firmware/voice_file.h
    std::string repo = here.substr(0, here.rfind("/internal/firmware/"));
    src.f = std::fopen((repo + "/characters/boop/voice/voice.bin").c_str(), "rb");
  }
  return src;
}

// Opens it as the voice file; false when it is missing.
inline bool open() { return source().f && voice::openFile(&source()); }

}  // namespace voicefile
