# SnipSnip

A tiny menu bar app for macOS: press **⌃⌥⌘T** (T for text), drag over any part of the screen, and the text inside it is copied to your clipboard.

- Text is read on your Mac with Apple's Vision framework. Nothing is sent to the internet.
- Works on anything you can see: images, videos, PDFs, screenshots, locked web pages.
- Recent captures: your last 10 captures are listed in the menu. Click one to copy it again. Stored only on this Mac, and you can turn it off.
- Settings: keep lists as lists, keep or join line breaks, a sound when copied, capture history, open at login.

## Run it
1. Open `Peel.xcodeproj` in Xcode (16 or later) and press ⌘R.
2. Look for the magnet icon in the menu bar.
3. Press the shortcut and drag over any text. SnipSnip uses macOS's own screenshot crosshair, so it needs no Screen Recording permission. Press Escape to cancel.

Requires macOS 14 Sonoma or later.
