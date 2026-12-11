<img src="docs/images/hero.jpg" alt="HostDeck: every user on every server, one click away. SSH, SFTP, Remote Desktop and VNC for macOS.">

<div align="center">

# HostDeck

**SSH, SFTP, Remote Desktop and VNC in one Mac app.**<br>
Save a server once with every account you use on it, then open them all with one click.

[![Latest release](https://img.shields.io/github/v/release/cha-afk/HostDeck?color=14b8a6&label=release)](https://github.com/cha-afk/HostDeck/releases/latest)
[![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-5bc274)](#requirements)
[![MIT license](https://img.shields.io/badge/license-MIT-a987ee)](LICENSE)

### [⬇&nbsp; Download for Mac](https://github.com/cha-afk/HostDeck/releases/latest/download/HostDeck-0.1.0.dmg)

<sub>Free and open source &nbsp;·&nbsp; No account &nbsp;·&nbsp; No tracking &nbsp;·&nbsp; Passwords stay encrypted on your Mac</sub>

</div>

<p align="center"><img src="docs/images/demo.gif" alt="Picking a host, then typing deploy in the ⌘K palette to find every matching host and user" width="100%"></p>

<br>

## Why HostDeck

Most remote apps save one login per server. If you log in to the same machine as `root`, `deploy` and `backup`, you end up with three copies of it to keep up to date.

HostDeck saves **the server once, with all its users**. One click on **Connect all** opens a tab for each of them.

<img src="docs/images/hosts-light.jpg" alt="A host with three users and a Connect all button">

<br>

## Features

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/images/editor.jpg" alt="The host editor with three users, tags and a colour">
<h4>One server, every user</h4>
Add as many users as you need. Passwords are saved encrypted on your Mac, and macOS never interrupts you for them. Colours and tags keep production apart from test.
</td>
<td width="50%" valign="top">
<img src="docs/images/palette.jpg" alt="The ⌘K palette listing every host and user that matches deploy">
<h4>⌘K to connect</h4>
Type part of a name, user, tag or address and press Return. Type <code>root@10.0.0.5</code> to connect somewhere new without saving it.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/images/settings-display.jpg" alt="Remote Desktop display settings">
<h4>Remote Desktop built in</h4>
Windows opens in a HostDeck tab and resizes with the window. Pick a fixed resolution, a sharp Retina picture and the colour quality.
</td>
<td width="50%" valign="top">
<img src="docs/images/settings-experience.jpg" alt="Remote Desktop speed presets and visual effects">
<h4>Fast on any network</h4>
<b>Fastest</b>, <b>Balanced</b> or <b>Best looking</b> in one click. If the connection drops, HostDeck reconnects by itself to the same session.
</td>
</tr>
</table>

**And also**

- **Split and broadcast:** see every session on a server side by side and type into all of them at once.
- **Windows keys:** Ctrl+Alt+Del, Task Manager, the Windows key, Win+L and more from the Keys menu.
- **Remote Desktop extras:** copy and paste both ways, sound on your Mac, a Mac folder shown as a drive in Windows.
- **Online dots:** green when a server answers, grey when it doesn't.
- **Touch ID lock:** optional, when HostDeck opens and after 5 minutes away.
- **Import** your `~/.ssh/config` and `.rdp` files.
- Light and dark mode, groups, favorites and recent hosts.

| Protocol | Opens in |
|---|---|
| SSH | A HostDeck tab, using your Mac's own `ssh`, so keys, agent and `~/.ssh/config` just work |
| SFTP | A HostDeck tab |
| Remote Desktop | A HostDeck tab, powered by [FreeRDP](https://www.freerdp.com) |
| VNC | macOS Screen Sharing |

<br>

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask cha-afk/tap/hostdeck
```

Or by hand:

1. [Download HostDeck](https://github.com/cha-afk/HostDeck/releases/latest/download/HostDeck-0.1.0.dmg), open it and drag **HostDeck** into **Applications**.
2. Open it. The first time, macOS says it can't check the app (it isn't signed with a paid Apple developer account yet). Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. Only once.
3. Click **+ New** to add a server, or press **⌘K** and type `user@host`.

If macOS asks to let HostDeck find devices on your local network, click **Allow**. It needs that to reach computers at home or in the office.

### Requirements

- macOS 15 or later
- An Intel Mac. Apple silicon should work through Rosetta but hasn't been tested yet.
- On macOS 13 or 14, [build it yourself](#build-it-yourself).

<details>
<summary><b>Build it yourself</b></summary>
<br>

You need Apple's Command Line Tools (Xcode isn't needed) and [Homebrew](https://brew.sh).

```bash
xcode-select --install
brew install cmake ninja openssl@4 jansson
git clone https://github.com/cha-afk/HostDeck.git && cd HostDeck
curl -LO https://github.com/FreeRDP/FreeRDP/archive/refs/tags/3.34.1.tar.gz
tar xzf 3.34.1.tar.gz && scripts/build-freerdp.sh FreeRDP-3.34.1
scripts/bundle.sh && open dist/HostDeck.app
```

`swift test` runs the tests. [How it works](docs/how-it-works.md) has the details.

</details>

<details>
<summary><b>Uninstall</b></summary>
<br>

If you installed it with Homebrew, `brew uninstall --zap hostdeck` does steps 1 and 2.

1. Quit HostDeck and move it from Applications to the Bin.
2. To remove your saved servers, delete `~/Library/Application Support/HostDeck`.
3. That folder also holds your saved passwords (encrypted). To remove their key too, open **Keychain Access**, search for `HostDeck Vault` and delete it.

</details>

<br>

## Shortcuts

| Keys | Does |
|---|---|
| **⌘K** | Find a server and connect |
| **⌘D** | Split: every session on this server side by side |
| **⇧⌘B** | Broadcast typing to all split sessions |
| **⇧⌘W** | Close the session |
| **⌘,** | Settings |

## Privacy

HostDeck has no account and sends nothing about you anywhere. It only connects to the servers you add.

- Passwords are stored **encrypted** (AES-256) in one file on your Mac. Its key is kept in the macOS Keychain.
- Your server list is one small file on your Mac.
- Passwords copied from a password manager are never sent to a remote PC.

[How it works](docs/how-it-works.md) explains the details.

## Credits

Made by [cha-afk](https://github.com/cha-afk). Built on [FreeRDP](https://www.freerdp.com), [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), [OpenSSL](https://www.openssl.org) and [Jansson](https://github.com/akheron/jansson). Their licences ship inside the app.

Released under the [MIT licence](LICENSE).
