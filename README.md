# Simple Clipboard

A menu-bar clipboard manager for macOS. It keeps a stack of copies, puts nine of them on numbered slots, and can store passwords in the Keychain.

Control-0 shows and hides the window. Control-1 through Control-9 copy those slots. The same shortcuts work from the numeric keypad.

## What it does

- New copies land in the first unlocked slot. Locked rows stay on their number.
- Click a row's number to move it to another slot. The moved row locks in place. If that slot is taken, the two rows swap.
- Lock a row so later copies do not push it. Unlocking leaves it on the same number.
- Passwords show a label and bullets. The secret stays in the Keychain, not in the history file. Hold the eye to reveal it. A copied password leaves the clipboard after 45 seconds.
- The gear opens settings: window opacity, and copy-on-hover (off by default).
- Drag any edge or corner to resize the window. Drag the title bar to move it. The size and position are remembered.
- Open at Login is in the ••• menu.

## Requirements

- macOS 14 or later
- Xcode, or another install that provides Swift 6 tools

## Build

```sh
./scripts/build-app.sh
open "build/Simple Clipboard.app"
```

The script builds a release binary, wraps it as `build/Simple Clipboard.app`, and ad-hoc signs it for this Mac. Move that app to `~/Applications` if you want it to stay after the next build. The build copy is unregistered from Launchpad so it does not appear twice.

```sh
swift test
```

## If the shortcuts do not register

Allow Simple Clipboard under Privacy & Security → Input Monitoring, then use the button in the window. Carbon hotkeys normally register without that permission. The permission is only needed when macOS refuses those hotkeys.

## Where your data lives

Clipboard history is in `~/Library/Application Support/SimpleClipboard/`. Password secrets are in the login Keychain under the service `com.bol.simpleclipboard.password`. Neither is part of this repository.

## Sharing a build

An ad-hoc signature only runs on the Mac that created it. Giving the app to someone else needs an Apple Developer ID signature and notarization. See the build script for the current signing step.

## License

MIT. See [LICENSE](LICENSE).
