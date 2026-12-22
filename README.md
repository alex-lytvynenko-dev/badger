<p align="center"><img src="docs/images/night-express.png" width="180" alt="Badger's icon: a badger as a night train coming out of a tunnel"></p>

<h1 align="center">Badger</h1>

<p align="center"><img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="Needs macOS 14 or later"></p>

<p align="center"><b>Keeps your SSH tunnels open.</b><br>
<a href="https://github.com/alex-lytvynenko-dev/badger/releases/latest/download/Badger.dmg">Download for Mac</a></p>

A small Mac app that keeps SSH tunnels open. If the remote computer goes down, Badger keeps trying and restores the tunnel within seconds of it coming back.

- The menu bar icon shows whether your tunnels are up, connecting, down or off.
- Each tunnel shows its own status and, when it is down, the reason.
- **Reconnect** restores a tunnel by hand.
- **Saved** holds the tunnels you want to keep. **Recent** holds the last ten you used, saved or not.
- The gear button next to a tunnel opens its settings, with everything you could set when creating it.
- Each tunnel has its own **Reconnect automatically** switch, on by default.
- Local, remote and SOCKS forwarding, and several tunnels at once.
- Badger tells you when a new version is out. It asks GitHub once a day and sends nothing about you or your tunnels; you can switch this off in Settings.
- Tunnels that were open when you quit are opened again at the next launch.

<p align="center"><img src="docs/images/window.png" width="620" alt="Badger's window with saved and recent tunnels"></p>

## Install

1. Download **[Badger.dmg](https://github.com/alex-lytvynenko-dev/badger/releases/latest/download/Badger.dmg)**, open it, and drag Badger to Applications.
2. Open Badger. The first time, macOS says it can't verify the app, because Badger isn't registered with Apple. Click **Done**, not Move to Trash.
3. Open **System Settings, Privacy & Security**, scroll down to the message about Badger, and click **Open Anyway**. You need to do this only once.

Badger runs on Apple silicon and Intel Macs with macOS 14 or later. On macOS 14, control-click Badger and choose **Open** instead of steps 2 and 3.

## Pick your badger

Night Express, Grand Portal, Métro Garden, Halo or Stained Glass: choose the Dock icon in Settings.

<p align="center">
<img src="docs/images/night-express.png" width="150" alt="Night Express" title="Night Express">
<img src="docs/images/grand-portal.png" width="150" alt="Grand Portal" title="Grand Portal">
<img src="docs/images/metro-garden.png" width="150" alt="Métro Garden" title="Métro Garden">
<img src="docs/images/halo.png" width="150" alt="Halo" title="Halo">
<img src="docs/images/stained-glass.png" width="150" alt="Stained Glass" title="Stained Glass">
</p>

## Build and run

Needs macOS 14 or later and Apple's command line tools (`xcode-select --install`). Xcode isn't needed.

```bash
scripts/build-app.sh
open build.noindex/Badger.app
```

To install it, drag `build.noindex/Badger.app` to Applications. `scripts/make-dmg.sh` makes the installer, `build.noindex/release/Badger.dmg`.

## Signing in

Badger runs the `ssh` that comes with macOS, so your keys, ssh agent and `~/.ssh/config` all work, and an alias from that file can be used as the address. Passwords aren't supported, because a tunnel has to come back without anyone typing. For a key with a passphrase, store the passphrase in the keychain once:

```bash
ssh-add --apple-use-keychain ~/.ssh/id_ed25519
```

The first time you connect to a computer, Badger shows its key and asks whether you trust it. Your answer counts for that computer only. A computer reached through a jump host needs the jump host to be known already: connect to it once in Terminal.

If a computer on your local network can't be reached, check that Badger is allowed in System Settings, Privacy & Security, Local Network.

## How reconnecting works

| Situation | What happens |
| --- | --- |
| The connection dies silently | Noticed after about 15 to 20 seconds |
| The remote computer is down | A new attempt 1, 2, then every 5 seconds after the last one ended; an attempt lasts up to 10 seconds |
| The Mac wakes or the network returns | A new attempt at once |
| The sign-in is refused | Slower attempts, up to 5 minutes apart, so that the server doesn't block you |

To see what happened to your tunnels in the last hour:

```bash
/usr/bin/log show --last 1h --predicate 'subsystem == "com.olytvynenko.badger"'
```

## Development

`Sources/TunnelCore` holds the engine and the lists, `Sources/TunnelApp` the interface. The tests start a private SSH server on a free port and take it down, freeze it and bring it back.

```bash
swift test
```

Tunnels are stored in `~/Library/Application Support/Badger/tunnels.json`. `BADGER_DATA_DIR` and `BADGER_SSH_CONFIG` point the app at another folder and SSH config, and `BADGER_RELEASE_FEED` at another source of the newest version. The icons are drawn in `Icons/*.svg`; run `swift scripts/render-icons.swift` after changing one. A debug build (`scripts/build-app.sh debug`) started with `BADGER_SNAPSHOT_DIR` saves pictures of its windows there and quits.

## License

[MIT](LICENSE)
