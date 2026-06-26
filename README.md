# WakeyWake ☕

A tiny macOS menu-bar app that keeps your Mac awake using the built-in
`caffeinate` command — no more typing it in the terminal.

- **Click** the menu-bar icon to drop down the menu, then toggle keep-awake on/off.
- The icon shows the current status: a **filled** cup ☕ when active, an **empty** cup when your Mac is allowed to sleep.
- The same menu has the extras: timed sessions, "keep display awake", launch at login, and quit.

It's a single Swift file with zero third-party dependencies — it just drives the
`caffeinate` tool that ships with macOS.

## Build

```sh
./build.sh            # builds WakeyWake.app
./build.sh --run      # builds, then launches it
./build.sh --install  # builds, then copies to /Applications
```

Requires the Xcode command-line tools (`swiftc`). Builds for macOS 13+.

## Run

Double-click `WakeyWake.app`, or `open WakeyWake.app`. It lives only in the menu
bar (no Dock icon). To remove it, just quit it and delete the `.app`.

## Sharing it with others

```sh
./package.sh          # builds a UNIVERSAL (arm64 + x86_64) .app
                      # → dist/WakeyWake.zip and dist/WakeyWake.dmg
```

Send the `.dmg` (drag-to-Applications) or the `.zip`.

### The Gatekeeper catch (free / ad-hoc route)

Without a paid Apple Developer account the app is **ad-hoc signed**, so the first
time someone opens a copy they downloaded, macOS blocks it. They clear it once:

- **System Settings ▸ Privacy & Security**, scroll down, click **"Open Anyway"**, or
- in Terminal: `xattr -dr com.apple.quarantine /Applications/WakeyWake.app`

After that it opens normally forever.

### Making it "just work" (notarized route)

To distribute with no warnings, enrol in the **Apple Developer Program** ($99/yr),
create a **Developer ID Application** certificate, then:

1. `package.sh` auto-detects the Developer ID cert and signs with the hardened
   runtime + timestamp (no script change needed).
2. Store notarization credentials once:
   ```sh
   xcrun notarytool store-credentials WakeyWake \
     --apple-id "you@example.com" --team-id "<TEAMID>" --password "<app-specific-password>"
   ```
3. Notarize and staple the ticket into the `.dmg`:
   ```sh
   xcrun notarytool submit dist/WakeyWake.dmg --keychain-profile WakeyWake --wait
   xcrun stapler staple dist/WakeyWake.dmg
   ```

Now any Mac opens it with a normal double-click.

## How it works

When activated, WakeyWake runs:

```
caffeinate -d -i -w <WakeyWake's pid>
```

- `-d` — keep the **display** awake (toggle off via the menu if you only want the
  system to stay awake).
- `-i` — prevent the system from idle-sleeping.
- `-w <pid>` — tie the power assertion to WakeyWake's lifetime. If WakeyWake ever
  crashes or is force-quit, `caffeinate` automatically releases the assertion, so
  your Mac is never left awake forever with no way to turn it off.

On toggle-off (and on normal quit) the `caffeinate` process is terminated and the
assertion released immediately. You can confirm the live state any time with:

```sh
pmset -g assertions
```

## Customising

- **Keep display awake** is on by default. Turn it off in the right-click menu to
  let the screen sleep while the system stays awake (`-i` only).
- Timed durations live in the `durations` array in `WakeyWake.swift`.
