// The data cache's line, 64 bytes where the core's build has 32. Drawing
// reads and writes rows of PSRAM, one after another, and most of its time
// is waiting for them: each wait brings twice as much. The ESP-IDF offers
// both sizes, but only as a build option of its own libraries, which come
// built, so it's set here as the IDF sets it at its start. What asks the
// cache its line size later (the DMA's upkeep) is told the new one.
#include <Arduino.h>
#include <esp_cpu.h>
#include <esp32s3/rom/cache.h>

namespace board {

// Call once, in setup, before the other core has work. While the cache is
// off nothing may read flash or PSRAM: this runs from the internal memory,
// its interrupts held and the other core stopped.
void IRAM_ATTR __attribute__((noinline)) wideCacheLines() {
  const uint32_t held = XTOS_SET_INTLEVEL(XCHAL_EXCM_LEVEL);
  const int other = !xPortGetCoreID();
  esp_cpu_stall(other);
  Cache_WriteBack_All();
  const uint32_t autoload = Cache_Suspend_DCache();
  Cache_Set_DCache_Mode(DCACHE_SIZE_32KB, CACHE_8WAYS_ASSOC, CACHE_LINE_SIZE_64B);
  Cache_Invalidate_DCache_All();
  Cache_Resume_DCache(autoload);
  esp_cpu_unstall(other);
  XTOS_RESTORE_INTLEVEL(held);
}

}  // namespace board
