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
| Step | What it does |
| --- | --- |
| packages | hyprland, quickshell, ghostty, sddm, matugen, awww, ffmpeg, cliphist, wl-clipboard, fonts, build tools; `mpvpaper` from the AUR via `paru` (installed in the `pre-packages` hook if missing) |
| services | enables `sddm.service` at boot (never starts it during setup), starts `NetworkManager` |
| dotfiles | copies `nvim`, `quickshell`, `hypr`, `ghostty`, `fish`, `Pictures/Wallpapers` into place |
| task | installs the Hyprland scroll overview plugin |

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
│   ├── components/      # shared pieces (the carousel)
│   ├── bar/             # bar (pill | strip style, clock, network picker)
│   ├── wallpaper/       # wallpaper picker (images + video wallpapers)
│   └── app-launcher/    # launcher (apps, clipboard, calculator)
├── hypr/                # → ~/.config/hypr
│   ├── hyprland.lua     # the compositor config
│   └── theme-borders.lua# border colors (default; rewritten by the engine)
├── ghostty/             # → ~/.config/ghostty
└── fish/                # → ~/.config/fish
Pictures/Wallpapers/     # → ~/Pictures/Wallpapers
```

### Keybinds

| Bind | Action |
| --- | --- |
| `Super + D` | launcher (apps / clipboard / calculator) |
| `Super + W` | wallpaper picker (3D carousel, videos become live wallpapers) |
| `Super + T` | theme picker (wallpaper-generated or a preset) |
| `Super + B` | show/hide the bar |

Right-click the network icon in the bar to pick a Wi-Fi network; left-click
toggles the Wi-Fi radio.

### IPC

```bash
qs ipc call theme toggle                 # the theme picker
qs ipc call theme setMode wallpaper      # palette from the wallpaper (matugen)
qs ipc call theme setMode preset         # palette from a preset
qs ipc call theme setTheme 3             # the 4th preset

qs ipc call wallpaper toggle             # the wallpaper carousel
qs ipc call wallpaper pick               # apply the wallpaper in the middle
qs ipc call wallpaper apply /path/to.jpg # apply a wallpaper directly
qs ipc call wallpaper setCategory gruvbox

qs ipc call bar toggle
qs ipc call bar toggleStyle              # pill <-> strip
qs ipc call bar setStyle strip
qs ipc call bar style                     # which style is active
```

```bash
qs ipc call bar toggleStyle     # pill <-> strip
qs ipc call bar setStyle strip   # explicit
qs ipc call bar style            # which one is active
```
