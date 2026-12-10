# How HostDeck works

The technical details behind the [README](../README.md): how sessions run, where things are stored, and how to build, test and release.

## Sessions

| Protocol | How it connects |
|---|---|
| SSH | In-app terminal tab ([SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) running the system `/usr/bin/ssh`), so `~/.ssh/config`, keys and ssh-agent all work |
| SFTP | In-app tab running `/usr/bin/sftp` |
| RDP | In-app tab drawn by FreeRDP 3. Right-click a user's **Connect** for "Open in Another RDP App" |
| VNC | Opens `vnc://` in macOS Screen Sharing |

## Where your data lives

- **Hosts:** `~/Library/Application Support/HostDeck/hosts.json`. No passwords in it. If the file can't be read, it's set aside (renamed) instead of being overwritten.
- **Passwords:** `~/Library/Application Support/HostDeck/passwords.vault`, encrypted with AES-256-GCM, readable only by you (file mode 600). Its random key is one Keychain item, "HostDeck Vault", which HostDeck creates itself. If the file can't be decrypted, it's set aside, never overwritten.
- **Settings:** the app's normal preferences (`app.hostdeck.HostDeck`).
- **Trusted RDP certificates:** FreeRDP keeps them in `~/.config/freerdp`.

## Why passwords aren't Keychain items

macOS asks for your login password whenever an app reads a Keychain item it didn't create, and an ad-hoc signed build counts as a new app after every update. With one item per user, that meant a prompt per user after each update. So HostDeck keeps all passwords in its own encrypted file and stores only the file's key in the Keychain: one item the app creates itself, which it can read without asking.

Passwords saved by older versions are moved into the file the first time they're used (macOS may ask one last time for each), and the old Keychain item is removed. If you click Deny, HostDeck won't try again for that user; it asks you for the password instead.

`scripts/make-signing-cert.sh` makes a self-signed "HostDeck Local Signing" certificate in `~/.hostdeck-signing`, and `scripts/bundle.sh` signs with it, so every build keeps the same identity and the key stays readable without a prompt. Back up `identity.p12` and `password` from that folder. Always sign releases with the same certificate.

## Saved SSH passwords

ssh is started with `SSH_ASKPASS` pointing at the HostDeck binary. When ssh asks for a password, the binary reads it from the password file and prints it. With a saved password the session uses `StrictHostKeyChecking=accept-new` (a new host is trusted on first use, a changed host key is still refused) and only one password try, so a wrong saved password can't lock the account.

## Input safety

Addresses and user names that start with `-` or contain spaces, line breaks or control characters are refused (in ⌘K, the editor, imports and again at connect time), and ssh/sftp get `--` before the destination. This blocks option injection such as `-oProxyCommand=…` and extra lines in generated `.rdp` files.

## Remote Desktop

`Sources/RDPBridge` is a small C wrapper around FreeRDP (connection on a background thread, software drawing, input, certificate prompts, clipboard, display resize, sound, drive sharing, reconnect). The Swift side is `RDPSessionView`; Settings are read from `RDPPrefs` when a connection starts.

- **Frames:** at most one picture is on its way to the screen at a time, so a busy Mac shows the newest picture instead of falling behind. The graphics pipeline (RDPGFX) is used when the server offers it.
- **Clipboard:** text copied on the Mac is offered to the remote PC (checked every second and when the tab gets focus); text copied there lands on the Mac. Items marked `org.nspasteboard.ConcealedType` (password managers) are never sent. Can be switched off in Settings.
- **Resize:** 0.4 s after the tab stops changing size, Windows is asked to match it (Display Control, Windows 8.1 / Server 2012 R2 and later). With a fixed resolution in Settings, or on older servers, the picture is scaled instead.
- **Retina:** off by default. On, the desktop is requested in real pixels (2× on Retina) at 200 % Windows scale: sharp text, four times the pixels.
- **Reconnect:** when the network drops, FreeRDP's auto-reconnect logs back into the same Windows session (up to 5 tries, no password prompt). A banner shows the attempt.
- **Wrong password:** when Windows refuses the user name or password, HostDeck asks again instead of leaving a dead tab.
- **Special keys:** the Keys menu sends real scancodes (Ctrl+Alt+Del, Windows key, …), pressed in order and released in reverse.
- **Shared folder:** the chosen Mac folder is redirected as a drive called "Mac".

## Online dots

Every minute, HostDeck opens a TCP connection to each host's port (3 s timeout) and closes it at once. Green means the port answered. Switch it off in **Settings > General**.

## Touch ID lock

Uses `LAContext` with `.deviceOwnerAuthentication` (Touch ID, or the Mac password). While locked, the window ignores clicks and typing and hides its contents from screen readers; sessions keep running. On a Mac with no way to authenticate, the lock turns itself off rather than locking you out.

## Testing

```bash
swift test
```

A live RDP test runs when `HOSTDECK_RDP_TEST_PORT` is set. FreeRDP's sample server works for this: build FreeRDP with `-DWITH_SERVER=ON -DWITH_SAMPLE=ON` in a separate build folder, then from its `server/Sample` folder:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -keyout server.key -out server.crt -days 2 -subj /CN=test
./sfreerdp-server --cert=server.crt --key=server.key --port=43389 &
HOSTDECK_RDP_TEST_PORT=43389 swift test --filter LiveServerTests
```

The stock sample server has no clipboard or display-control channel. Apply `scripts/rdp-test-server.patch` to the FreeRDP source (`patch -p0` from the source root) to add both, plus a short test tone, then also set `HOSTDECK_RDP_TEST_CLIPBOARD=1`. Set `HOSTDECK_RDP_TEST_RECONNECT=1` and restart the server once the test says it's ready to check auto-reconnect.

## Layout

```
Sources/HostDeckCore   model, launch commands, quick-connect, ssh-config and .rdp parsers (tested)
Sources/HostDeck       SwiftUI app, saved passwords, terminal and RDP tabs, settings, lock
Sources/RDPBridge      C wrapper around FreeRDP
scripts/bundle.sh      builds dist/HostDeck.app and copies FreeRDP, OpenSSL and jansson into it
scripts/release.sh     Developer ID signing, notarization, DMG
scripts/build-freerdp.sh          builds FreeRDP into vendor/freerdp
scripts/make-icon.swift           regenerates Resources/AppIcon.icns
scripts/make-acknowledgements.sh  regenerates Resources/Acknowledgements.txt (licences shipped in the app)
```

FreeRDP built by `scripts/build-freerdp.sh` only matches the building Mac's CPU. For one download that runs natively on both Intel and Apple silicon, build it for both and merge with `lipo`.

## Releasing

1. Join the Apple Developer Program and create a **Developer ID Application** certificate.
2. Save notarization credentials once (`xcrun notarytool store-credentials hostdeck-notary …`, see `scripts/release.sh`).
3. `SIGN_ID="Developer ID Application: Name (TEAMID)" VERSION=0.1.0 scripts/release.sh`
4. Upload `dist/HostDeck-0.1.0.dmg` to a GitHub release.

The app isn't sandboxed (it runs `/usr/bin/ssh`), so it ships outside the Mac App Store.
