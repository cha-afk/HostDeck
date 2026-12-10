<a href="#install"><img src="docs/images/hero.jpg" alt="HostDeck: every user on every server, one click away. SSH, SFTP, Remote Desktop and VNC for macOS."></a>

<div align="center">

# HostDeck

**The Mac remote-access app built for many users on one server.**<br>
Save a host once with every account you log in with, then open them all with one click.

[![Latest release](https://img.shields.io/github/v/release/cha-afk/HostDeck?color=14b8a6&label=release)](https://github.com/cha-afk/HostDeck/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/cha-afk/HostDeck/total?color=5b9bf0)](https://github.com/cha-afk/HostDeck/releases)
[![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-5bc274)](#will-it-work-on-my-mac)
[![MIT license](https://img.shields.io/badge/license-MIT-a987ee)](LICENSE)

[Features](#features) &nbsp;·&nbsp; [Install](#install) &nbsp;·&nbsp; [Shortcuts](#keyboard-shortcuts) &nbsp;·&nbsp; [How it works](docs/how-it-works.md)

<sub>SSH &nbsp;·&nbsp; SFTP &nbsp;·&nbsp; Remote Desktop &nbsp;·&nbsp; VNC &nbsp;·&nbsp; No account &nbsp;·&nbsp; No tracking &nbsp;·&nbsp; Passwords stay in your Keychain &nbsp;·&nbsp; Free and open source</sub>

</div>

<br>

<img src="docs/images/hosts-light.jpg" alt="HostDeck in light mode: hosts with colour marks and tags on the left, the selected host with its three users and a Connect all button on the right">

<br>

## Features

### One host, every user

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/images/editor.jpg" alt="The host editor: protocol, name, address, port, group, tags, colour, and three users with passwords saved in the Keychain">
<h4>Save every account once</h4>
One address, as many users as you log in with: <code>root</code>, <code>deploy</code>, <code>Administrator</code>… Each password goes into the macOS Keychain, never into a file. Give hosts a <b>colour</b> and <b>tags</b> so production never looks like test.
</td>
<td width="50%" valign="top">
<img src="docs/images/palette.jpg" alt="The command palette: typing deploy lists every host and user that matches">
<h4>⌘K to connect to anything</h4>
Press <kbd>⌘</kbd> <kbd>K</kbd>, type part of a host, user, tag or address, press Return. Type <code>root@10.0.0.5</code> to connect somewhere new without saving it first.
</td>
</tr>
</table>

**Connect all** opens a tab for every user on the host at once. **Split** shows them side by side, and **Broadcast** types the same command into all of them.

### Remote Desktop that feels right

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/images/settings-display.jpg" alt="Display settings: resolution, sharp Retina picture, Windows text size and colour quality">
<h4>Display your way</h4>
Fit the window or pick a fixed resolution, switch on a sharp Retina picture, set the Windows text size and the colour quality. Windows resizes its desktop as you resize the window.
</td>
<td width="50%" valign="top">
<img src="docs/images/settings-experience.jpg" alt="Experience settings: Fastest, Balanced and Best looking presets, and six Windows visual effects">
<h4>Fast on any connection</h4>
<b>Fastest</b>, <b>Balanced</b> or <b>Best looking</b> in one click, or switch each Windows effect yourself. If the network drops, HostDeck <b>reconnects by itself</b> to the same Windows session.
</td>
</tr>
</table>

**Also inside the Remote Desktop tab:** a **Keys** menu for Ctrl+Alt+Del, Task Manager, the Windows key, Win+L and other keys a Mac keyboard can't send, text copy and paste in both directions, sound on your Mac, a Mac folder shown in Windows as a drive, and the admin (console) session.

### Everything else you'd expect

<table>
<tr>
<td width="50%" valign="top">
<h4>See what's online</h4>
A green dot on each host that answers right now, grey when it doesn't. Checked every minute, in the background.
<h4>Touch ID lock</h4>
Turn it on and HostDeck asks for Touch ID or your Mac password when it opens and after 5 minutes away. Your sessions keep running behind the lock.
<h4>Imports</h4>
Bring in your <code>~/.ssh/config</code> and <code>.rdp</code> files. Files for the same PC become one host with several users.
</td>
<td width="50%" valign="top">
<img src="docs/images/about.jpg" alt="The About window: HostDeck version 0.1.0, made by cha-afk, built with FreeRDP, SwiftTerm, OpenSSL and Jansson">
</td>
</tr>
</table>

Light and dark mode, groups, favorites, recent hosts and search by name, IP, user or tag.

| Protocol | Opens in |
|---|---|
| **SSH** | A HostDeck tab, using your Mac's own `ssh`, so your keys, agent and `~/.ssh/config` all work |
| **SFTP** | A HostDeck tab running `sftp` |
| **Remote Desktop (RDP)** | A HostDeck tab, drawn by [FreeRDP](https://www.freerdp.com) |
| **VNC** | macOS Screen Sharing |

<br>

## Install

**1.** Download **HostDeck .dmg** from the [latest release](https://github.com/cha-afk/HostDeck/releases/latest), open it and drag HostDeck into Applications.

**2.** Open HostDeck from Applications. The first time, macOS says it can't check the app, because it isn't signed with a paid Apple developer account yet. Open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

**3.** Click **+ New** to add a host, or press <kbd>⌘</kbd> <kbd>K</kbd> and type `user@host`. If macOS asks whether HostDeck may find devices on your local network, click **Allow**: it needs that to reach computers on your network and to show which ones are online.

<a id="will-it-work-on-my-mac"></a>
<details>
<summary><b>Will it work on my Mac?</b></summary>
<br>

| Your Mac | Status |
|---|---|
| Intel Mac, macOS 15 | Works (built and tested here) |
| Apple silicon, macOS 15 | Should work through Rosetta, untested |
| macOS 13 or 14 | Build it yourself (below); the download needs macOS 15 |

</details>

<details>
<summary><b>Build it yourself instead</b></summary>
<br>

You need Apple's Command Line Tools (not Xcode) and [Homebrew](https://brew.sh). FreeRDP is built once into `vendor/`:

```bash
xcode-select --install
brew install cmake ninja openssl@4 jansson
git clone https://github.com/cha-afk/HostDeck.git
cd HostDeck
curl -LO https://github.com/FreeRDP/FreeRDP/archive/refs/tags/3.34.1.tar.gz
tar xzf 3.34.1.tar.gz && scripts/build-freerdp.sh FreeRDP-3.34.1
scripts/bundle.sh && open dist/HostDeck.app
```

`swift test` runs the tests. See [How it works](docs/how-it-works.md) for the details.

</details>

<details>
<summary><b>Remove</b></summary>
<br>

1. Quit HostDeck and delete it from Applications.
2. To delete your hosts too, remove the `HostDeck` folder in `~/Library/Application Support`.
3. Saved passwords are in **Keychain Access**: search for `HostDeck` and delete them.

</details>

<br>

## Keyboard shortcuts

| Keys | Does |
|---|---|
| <kbd>⌘</kbd> <kbd>K</kbd> | Find a host and connect, or connect to `user@host` |
| <kbd>⌘</kbd> <kbd>D</kbd> | Split: every session on this host side by side |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>B</kbd> | Broadcast typing to all split panes |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>W</kbd> | Close the session |
| <kbd>⌘</kbd> <kbd>,</kbd> | Settings |

<br>

## Your data stays yours

HostDeck has no account and sends nothing about you anywhere. It only connects to the computers you add. Passwords live in the macOS Keychain, never in a file; your host list is one small file in `~/Library/Application Support/HostDeck`. Passwords copied from a password manager are never sent to a remote PC. Addresses and user names that could sneak options into `ssh` are refused. [See exactly how it works](docs/how-it-works.md).

## Credits

Made by [cha-afk](https://github.com/cha-afk). Built on [FreeRDP](https://www.freerdp.com), [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), [OpenSSL](https://www.openssl.org) and [Jansson](https://github.com/akheron/jansson); their licences ship inside the app.

## License

[MIT](LICENSE)
