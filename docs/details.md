# Building AR Desk

[Back to the front page](../README.md)

## Build it

```sh
cd mac && ./build.sh      # builds AR Desk.app
xcodegen                  # makes ARDesk.xcodeproj, then run it on a real iPhone
```

The phone and Mac share a 32-character token that stays out of git. The Mac reads `~/.config/deskcast/token`, and the phone gets it from `ARDesk/DeskcastToken.swift`.

## What's in the deck
| Folder | What |
|---|---|
| `ARDesk/` | iPhone app (SwiftUI, ARKit, SceneKit, Vision) |
| `mac/` | Mac app: `main.swift` (streaming), `ui.swift` (window), `build.sh` |
| `project.yml` | XcodeGen project definition |
