# Dux Modular Shell (dms)

![DMS on Sway with the dashboard open, showing the calendar, notifications and media controls above the dock](docs/screenshots/shell.png)

[![Documentation](https://img.shields.io/badge/docs-duxlabs.dev-9ccbfb?style=for-the-badge&labelColor=101418)](https://duxlabs.dev/docs)
[![GitHub stars](https://img.shields.io/github/stars/duxlabs-dev/dux-shell?style=for-the-badge&labelColor=101418&color=ffd700)](https://github.com/duxlabs-dev/dux-shell/stargazers)
[![GitHub License](https://img.shields.io/github/license/duxlabs-dev/dux-shell?style=for-the-badge&labelColor=101418&color=b9c8da)](https://github.com/duxlabs-dev/dux-shell/blob/master/LICENSE)
[![GitHub release](https://img.shields.io/github/v/release/duxlabs-dev/dux-shell?style=for-the-badge&labelColor=101418&color=9ccbfb)](https://github.com/duxlabs-dev/dux-shell/releases)
[![Arch version](https://img.shields.io/archlinux/v/extra/x86_64/dux-shell?style=for-the-badge&labelColor=101418&color=9ccbfb)](https://archlinux.org/packages/extra/x86_64/dux-shell/)
[![AUR version (git)](<https://img.shields.io/aur/version/dux-shell-git?style=for-the-badge&labelColor=101418&color=9ccbfb&label=AUR%20(git)>)](https://aur.archlinux.org/packages/dux-shell-git)
[![Ko-Fi donate](https://img.shields.io/badge/donate-kofi?style=for-the-badge&logo=ko-fi&logoColor=ffffff&label=ko-fi&labelColor=101418&color=f16061&link=https%3A%2F%2Fko-fi.com%2Fduxlabs)](https://ko-fi.com/duxlabs)
[![Discord](https://img.shields.io/discord/1387519366651842574?style=for-the-badge&labelColor=101418&color=9ccbfb&label=Discord)](https://discord.gg/ppWTpKmPgT)

Dux Modular Shell (DMS) is a complete desktop shell for niri, Hyprland, MangoWC, Sway, labwc, Miracle WM, Umbriel and any Wayland compositor that implements [layer-shell](https://wayland.app/protocols/wlr-layer-shell-unstable-v1).

It replaces Waybar, swaylock, swayidle, mako, fuzzel and everything else you'd normally piece together to build a desktop.

## Install

If you already have a Wayland compositor, follow the [installation instructions for your distro](https://duxlabs.dev/docs/dms/installation).

Setting up a new Linux desktop? The [Dux installer](https://duxlabs.dev/docs/duxinstall) can set up DMS, your compositor and keybinds in one go.

```sh
curl -fsSL https://install.duxlabs.dev | sh
```

On FreeBSD, grab the `dms-full-freebsd` archive for your architecture from [Releases](https://github.com/duxlabs-dev/dux-shell/releases). The [FreeBSD guide](distro/freebsd/README.md) covers building the runtime, native audio, Wi-Fi and power management.

### Dependencies

DMS uses [dux-qt-runtime](https://github.com/duxlabs-dev/dux-qt-runtime) and a Wayland compositor with layer shell support.

## Usage

### CLI

Run `dms run` from your compositor's startup config, or try it from a terminal.

```sh
dms run -d
dms ipc call launcher toggle
dms ipc call control-center toggle
dms ipc list
```

[More IPC examples](https://duxlabs.dev/docs/dms/keybinds-ipc).

## Development

If you already have DMS installed, you can run the UI straight from a checkout.

```sh
git clone --recurse-submodules https://github.com/duxlabs-dev/dux-shell.git
cd dux-shell
dms run -c "$PWD/quickshell"
```

Edit the QML in [quickshell/](quickshell) and the shell reloads when you save. If you're working on the Go daemon or CLI in [core/](core), use `make run` from the repo root to build and run your changes.

See [CONTRIBUTING.md](CONTRIBUTING.md) for build dependencies and editor setup, or the [plugin guide](https://duxlabs.dev/docs/dms/plugins-overview) to write your own widget.

## Credits

Thanks to all our [contributors](https://github.com/duxlabs-dev/dux-shell/graphs/contributors) and [translators](https://poeditor.com/join/project/kyeCPTpmJM) for the work you put into every DMS release.

Special thanks to [YaLTeR](https://github.com/YaLTeR) for [niri](https://github.com/niri-wm/niri).

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=duxlabs-dev/dux-shell&type=Date&legend=top-left)](https://www.star-history.com/#duxlabs-dev/dux-shell&Date)

## Contributing

Ask questions in [Discussions](https://github.com/duxlabs-dev/dux-shell/discussions). PRs are welcome. Write the description yourself and include a screenshot or video for UI changes. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) · Copyright © 2025–2027 Dux Labs
