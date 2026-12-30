![A Mac screen standing on a playing card, seen through an iPhone. This picture is a 3D recreation](docs/app.png)

# AR Desk

**Alpha:** it works, but it's rough and features may be missing.

Put a playing card on your desk, look at it through your iPhone, and a Mac window is standing on it.

- Each card shows something: your whole screen, one window, your calendar or notifications.
- Move the card and the window moves too.
- **Headset mode** works with a phone-holder VR headset.
- **Live View** puts what you see on your Mac, for video calls.

*The picture is a 3D recreation of the app.*

## Install

```sh
git clone https://github.com/zacfink/ar-desk.git && cd ar-desk
mac/build.sh    # puts AR Desk in Applications and opens it
```

It needs macOS 14 and Apple's command line tools (`xcode-select --install`). Say yes when it asks to record your screen. Then put [AR Desk on your iPhone](https://github.com/zacfink/ar-desk-ios).

[What's in the deck](docs/details.md)
