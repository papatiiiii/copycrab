# Copycrab

A tiny menu bar app for macOS: press **⇧⌘2** (or your own shortcut, set in Settings), drag over any part of the screen, and the text inside it is copied to your clipboard.

- Text is read on your Mac with Apple's Vision framework. Nothing is sent to the internet.
- Works on anything you can see: images, videos, PDFs, screenshots, locked web pages.
- Recent captures: your last 15 captures are in the menu (5 up front, the rest under Older). Click one to copy it again. Stored only on this Mac, and you can turn it off.
- Settings: keep lists as lists, keep or join line breaks, crab sounds, capture history, open at login.

## Run it
1. Open `Peel.xcodeproj` in Xcode (16 or later) and press ⌘R.
2. Look for the crab in the menu bar.
3. The first time, macOS asks you to allow Screen Recording for Copycrab. Turn it on in System Settings › Privacy & Security › Screen Recording, then quit and reopen Copycrab.

Requires macOS 14 Sonoma or later.
