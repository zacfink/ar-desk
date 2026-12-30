# What's in AR Desk

[Back to the front page](../README.md)

The phone and Mac share a 32-character secret, so only your phone can connect. It's made for you the first time you build either one, and kept in `~/.config/deskcast/token`.

| File | What |
|---|---|
| `mac/main.swift` | Streams your screen, windows and notifications |
| `mac/ui.swift` | The window where you choose what each card shows |
| `mac/build.sh` | Builds it and puts it in Applications |
| `mac/selftest.py` | Checks the phone connection, with the app open |
| [ar-desk-ios](https://github.com/zacfink/ar-desk-ios) | The iPhone app (SwiftUI, ARKit, SceneKit, Vision) |
