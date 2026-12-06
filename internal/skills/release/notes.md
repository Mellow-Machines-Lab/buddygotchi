Boop for macOS 14 or later, and the kit that puts Boop on a Waveshare ESP32-S3-Touch-AMOLED-2.06.

**The app**

1. Download `Boop-*.zip`, unzip it, and move Boop to Applications.
2. Open it. macOS stops it the first time, since this build isn't notarized: open System Settings, Privacy & Security, scroll down and press **Open Anyway**.
3. Allow Bluetooth when it asks.

No board yet? In setup, choose **No board? Put me on your screen**. Boop then lives on your Mac's screen, as a little board you can poke, carry and talk to. It asks for no Bluetooth.

**The board** (once, for a new board)

1. Download `Boop-board-*.zip` and unzip it.
2. Plug the board into the Mac with a USB-C cable that carries data.
3. Double-click **Flash Boop.command**. If macOS stops it, press **Open Anyway** in Privacy & Security as above. Boop's face comes up in about a minute.
4. For Boop's voice, copy the `boop` folder in `card` onto a microSD card formatted FAT32 (32 GB or smaller), so the card has `boop/voice.bin`. Put the card in and press the board's RESET button.

After that the app updates the board itself, from Settings.
