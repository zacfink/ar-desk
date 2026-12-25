# AR Desk

An iPhone app that pins floating panels to playing cards on a real desk, plus a Mac app that streams your screen onto them.

- **Cards become panels.** ARKit finds each card and holds a panel above it: Mac screen, individual Mac windows, calendar, notifications.
- **Mac app.** Pick what each card shows. It captures the screen with ScreenCaptureKit and finds the phone over Bonjour.
- **Headset mode.** Side-by-side view for a phone-holder VR headset.
- **Live View.** The phone streams its own screen back to a Mac window, for demos over a video call.

## Layout
| Folder | What |
|---|---|
| `ARDesk/` | iPhone app (SwiftUI, ARKit, SceneKit, Vision) |
| `mac/` | Mac app: `main.swift` (streaming), `ui.swift` (window), `build.sh` |
| `project.yml` | XcodeGen project definition |

## Build
```sh
cd mac && ./build.sh      # builds AR Desk.app
xcodegen                  # regenerates ARDesk.xcodeproj, then run on a real iPhone
```
The phone and Mac share a 32-character token. It is kept out of git: the Mac reads `~/.config/deskcast/token`, and the phone gets it from `ARDesk/DeskcastToken.swift`.
