#!/bin/sh
# Writes Boop's firmware onto a new board. Double-click it with the board
# plugged in over USB-C. (Made by internal/skills/release/release.sh.)
cd "$(dirname "$0")" || exit 1
# A download is quarantined, which would stop linkkit-flash from starting.
xattr -dr com.apple.quarantine . 2>/dev/null
# With more than one USB serial device plugged in (a phone, another board), ask which.
port=${1:-}
if [ -z "$port" ] && [ "$(ls /dev/cu.usbmodem* 2>/dev/null | wc -l)" -gt 1 ]; then
  echo "More than one USB device is plugged in:"
  ls /dev/cu.usbmodem* | cat -n
  printf "Unplug the others and run this again, or type the number of Boop's board: "
  read -r n
  port=$(ls /dev/cu.usbmodem* | sed -n "${n}p")
  [ -n "$port" ] || { echo "No such number."; exit 1; }
fi
echo "Writing Boop onto the board. It takes about a minute."
if ./linkkit-flash ${port:+--port "$port"} --chip esp32s3 --flash-size 16MB \
    0x0:firmware/bootloader.bin 0x8000:firmware/partitions.bin \
    0xe000:firmware/boot_app0.bin 0x10000:firmware/firmware.bin; then
  echo
  echo "Done. Boop's face should be on the screen. If the screen stays dark, press the board's RESET button."
  echo "Next: copy the boop folder in card/ onto a FAT32 microSD card, put the card in, and press RESET."
else
  echo
  echo "That didn't work. Check the cable carries data and only one board is plugged in."
  echo "Then put the board in download mode: hold BOOT, press RESET, let go of BOOT. Run this again."
fi
