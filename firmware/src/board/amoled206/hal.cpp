// The AMOLED board's own part of BoardHal: the shared
// I2C bus, touch and card, and the drawing helper on the other core.
#include <Arduino.h>
#include <Wire.h>

#include "board/board_hal.h"
#include "board/card.h"
#include "board/config.h"
#include "board/touch.h"

namespace board {

void startHelper();     // amoled206/helper.cpp
void wideCacheLines();  // amoled206/cache.cpp

void BoardHal::begin() {
  wideCacheLines();
  pinMode(pins::kMainButton, INPUT_PULLUP);
  Wire.begin(pins::kI2cSda, pins::kI2cScl, 400000);  // touch now, the codec in audioBegin
  touchBegin();
  cardBegin();    // the voice file; dbg.ping's `card` says whether it's there
  startHelper();  // the other core draws part of each native frame
}

}  // namespace board
