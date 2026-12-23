# ProjectorBar

A Mac menu bar app (macOS 13 or later) that controls a Panasonic projector, or any other
PJLink projector, over the network: on, off, blank screen and input.

## Install from the DMG

1. Download [ProjectorBar.dmg](https://github.com/TrEKi722/panasonic-projector-controller/releases/latest/download/ProjectorBar.dmg), open it and drag ProjectorBar to Applications.
2. Open it. The app isn't signed with an Apple developer account, so macOS blocks it the
   first time. Go to System Settings > Privacy & Security and click **Open Anyway**.
3. Allow Local Network access when macOS asks.
4. Click the projector icon in the menu bar. Enter the projector's IP address and click Save.

To publish a new version, raise the version in `Info.plist`, then create a release on
GitHub with a matching new tag such as `v1.1`. GitHub Actions builds the DMG and attaches it.

## Projector setup

- Connect the projector to the network and reserve its IP address in the router.
- Turn on PJLink (TCP port 4352).
- If it can't be turned on from standby, change its standby mode from ECO to a network mode.

## Build it yourself

    bash build.sh        # install in ~/Applications and open
    bash build.sh dmg    # create dist/ProjectorBar.dmg

This needs Apple's command line tools (`xcode-select --install`). macOS may ask for Local
Network access again after an update. Signing with an Apple-issued identity avoids that:
`SIGN_IDENTITY="Developer ID Application: …" bash build.sh`

## Code

- `Sources/PJLink`: the projector control code.
- `Sources/ProjectorBar`: the menu bar app.
- `swift test` runs the control code against a simulated projector. On a Mac it needs full Xcode.
