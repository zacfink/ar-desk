![Three playing cards on a wooden desk, each with a glowing panel standing above it: a calendar, a Mac window and messages](docs/cover.png)

# AR Desk

Put a playing card on your desk and look at it through your iPhone. A Mac window is standing on it.

Every card is a screen: your whole Mac, one window, your calendar or your notifications. Move the card and the screen moves with it.

## Deal yourself in

1. Open the Mac app and pick what each card shows.
2. Open the iPhone app on the same Wi-Fi. They find each other.
3. Lay down a card and point the phone at it.

**Headset mode** splits the view for a phone-holder VR headset. **Live View** sends what the phone sees back to a Mac window, so you can show it on a video call.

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
