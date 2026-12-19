# dotfiles

One-click setup for an Arch-based Hyprland desktop.

The machine is described declaratively in
[`.config/mise/config.toml`](.config/mise/config.toml): system packages, system
files, services and the user configs. `mise` applies it and gets out of the way.

## New machine

```bash
# 1. install mise (Arch) — or: curl -fsSL https://mise.run | sh
sudo pacman -S mise

# 2. bootstrap everything
mise bootstrap --from <this-repo-url> --from-dir ~/.dotfiles --config-dir .config/mise
```

`mise` is a one-shot tool here: it applies the config below and then gets out of
the way. Nothing in your session needs it afterwards, so it does not have to be
activated in your shell. (If you want it in your shell anyway: `mise activate
fish | source` — with the curl install use `~/.local/bin/mise activate fish |
source`.)

The bootstrap run:

| Step | What it does |
| --- | --- |
| packages | hyprland, quickshell, ghostty, sddm, matugen, awww, mpvpaper, ffmpeg, cliphist, wl-clipboard, fonts, build tools |
| files | `/etc/sddm.conf.d/theme.conf` (SDDM greeter theme) |
| services | enables `sddm.service` at boot (never starts it during setup) |
| repos | clones `Darkkal44/qylock` → lockscreen themes + SDDM theme |
| dotfiles | copies `nvim`, `quickshell`, `hypr`, `ghostty`, `fish`, `Pictures/Wallpapers` into place |
| task | wires the qylock lockscreen themes and the SDDM theme |

Re-run it any time:

```bash
mise bootstrap --only dotfiles --yes    # refresh the user configs
mise bootstrap --update --yes           # refresh packages + repos too
```

## Layout

```
.config/
├── mise/config.toml     # the machine description (packages, files, services, dotfiles)
├── nvim/                # → ~/.config/nvim
├── quickshell/          # → ~/.config/quickshell
│   ├── theme-switcher/  # the theme engine (Theme.qml) + the picker panel
│   ├── components/      # shared pieces (tiled picker, launcher theme adapter)
│   ├── bar/             # bar (pill | strip style, clock, network picker)
│   ├── wallpaper/       # wallpaper picker (images + video wallpapers)
│   ├── lockscreen/      # lockscreen theme picker (qylock themes)
│   └── app-launcher/    # launcher (apps, clipboard, opacity, calculator)
├── hypr/                # → ~/.config/hypr
├── ghostty/             # → ~/.config/ghostty
└── fish/                # → ~/.config/fish
Pictures/Wallpapers/     # → ~/Pictures/Wallpapers
sddm/theme.conf          # → /etc/sddm.conf.d/theme.conf
```

## The theme engine

`quickshell/theme-switcher/Theme.qml` is a QML singleton — no helper binary, no
scripts. It keeps 43PR's semantics:

- one **semantic palette** (`bg`, `fg`, `accent`, `border`, …), always complete
  because every source is merged onto the default palette;
- a palette comes from a **preset** (`quickshell/presets.json`, converted from
  43PR's presets) or from **matugen** (the current wallpaper);
- **appearance** (light/dark) is inferred from the background luminance.

Two consumers, both live processes:

- **quickshell** — the palette is applied in memory, so the UI changes instantly;
- **hyprland** — the accent/border colours are pushed with `hyprctl keyword`.

State lives in `~/.local/state/quickshell/theme.json`
(`mode`, `preset`, `wallpaper`, `appearance`, `palette`), so the desktop comes
back the way you left it after a reboot.

### Keybinds

| Bind | Action |
| --- | --- |
| `Super + D` | launcher (apps / clipboard / opacity / calculator) |
| `Super + W` | wallpaper picker (tiled, videos become live wallpapers) |
| `Super + T` | theme picker (wallpaper-generated or a preset) |
| `Super + L` | lockscreen theme picker (qylock themes) |
| `Super + Alt + L` | lock the screen |
| `Super + B` | show/hide the bar |

Right-click the network icon in the bar to pick a Wi-Fi network; left-click
toggles the Wi-Fi radio.

### Bar style

```bash
qs ipc call bar toggleStyle     # pill <-> strip
qs ipc call bar setStyle strip  # explicit
```
