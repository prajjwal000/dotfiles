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

## The theme engine

`quickshell/theme-switcher/Theme.qml` is a QML singleton — no helper binary, no
scripts. It owns the one palette of the desktop:

- one **semantic vocabulary** of fourteen roles (`bg`, `surface`, `fg`,
  `accent`, `border`, `ok`, …), always complete because every source is merged
  onto the default palette;
- a palette comes from a **preset** (`quickshell/presets.json`) or from
  **matugen** (the current wallpaper);
- **light/dark** is read off the background, so there is no second setting to
  keep in sync.

The palette is a **pure function of its source**: matugen is asked for the
scheme of the wallpaper (`-m smart`, so it decides light or dark itself) and
for a specific source color (`--prefer darkness`, so it never asks), and the
colors are read from the `default` key of matugen's output. The same wallpaper
therefore always produces the same palette — there is nothing to regenerate.

Two consumers:

- **quickshell** — the palette is applied in memory, so the UI changes instantly;
- **hyprland** — the theme engine writes `~/.config/hypr/theme-borders.lua` in
  place. Hyprland watches its required Lua modules, so saving that file reloads
  the config and applies the border colors at runtime — no IPC call needed.

State lives in `~/.config/quickshell`, the generated compositor module lives
with the other hyprland files:

| File | What |
| --- | --- |
| `~/.config/quickshell/theme.conf` | the theme state: mode, preset, palette |
| `~/.config/quickshell/wallpaper.conf` | the current wallpaper |
| `~/.config/quickshell/bar.conf` | the bar style |
| `~/.config/quickshell/launcher.conf` | launcher settings + app history/counts and calc history |
| `~/.config/hypr/theme-borders.lua` | the border colors, written by the engine |

`hyprland.lua` just requires `theme-borders.lua` (committed with defaults and
rewritten in place by the engine); commenting out that one `require` line
falls back to the plain border colors. `WallpaperService` owns the wallpaper:
it applies it, restores it at startup and keeps `wallpaper.conf`; the theme
engine follows the wallpaper choice through it.

### Keybinds

| Bind | Action |
| --- | --- |
| `Super + D` | launcher (apps / clipboard / calculator) |
| `Super + W` | wallpaper picker (3D carousel, videos become live wallpapers) |
| `Super + T` | theme picker (wallpaper-generated or a preset) |
| `Super + B` | show/hide the bar |

Right-click the network icon in the bar to pick a Wi-Fi network; left-click
toggles the Wi-Fi radio.

### The wallpaper picker

`quickshell/components/Carousel.qml` is a port of 43pr's wallpaper picker: a
horizontal strip of tiles in 3D perspective. The tile in the middle of the
screen is the biggest one, the tiles next to it tilt away from the viewer,
shrink with a falloff curve and fade towards the edges. The strip loops
forever, so there is never an end. The wallpaper folders show up as a category
rail at the bottom.

Nothing is decoded while the picker is closed: the model is empty, so not a
single tile exists until it is opened.

The wallpapers are 4K (up to 25 MB), and PNG has to be decompressed completely
before it can be scaled, so the tiles would show up empty for a moment. The
picker therefore loads **thumbnails**: ffmpeg scales every wallpaper to 500px
once into `~/.cache/quickshell/thumbs/` and the picker uses those. The cache
is built in the background and only when something is missing. The same frame
is what a video wallpaper is themed from, since matugen cannot read a video.

### The theme picker

The picker is one list: **Wallpaper** first, then the 27 presets. There is no
mode switch — picking an entry *is* the choice.

Browsing previews the theme on the whole desktop (through a separate preview
palette, so leaving the picker restores exactly what was there before);
clicking or pressing enter commits it.

Picking a wallpaper always regenerates the palette when the mode is
`wallpaper` - there is nothing to press afterwards.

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

### The greeter

SDDM is installed and enabled at boot, with its own theme. There is no
lockscreen module and no greeter theme in this repo - if you want a themed
greeter, install a theme into `/usr/share/sddm/themes` and point
`/etc/sddm.conf` at it:

```bash
[Theme]
Current=<theme-name>
```

### Testing a staged copy

`qs ipc` talks to the instance whose config path is `~/.config/quickshell`, so
a copy that lives somewhere else needs `QS_CONFIG_PATH`:

```bash
QS_CONFIG_PATH=/tmp/opencode/quickshell qs ipc call wallpaper toggle
# keep the generated compositor module out of ~/.config/hypr:
QS_HYPR_THEME_PATH=/tmp/opencode/hypr/theme-borders.lua qs -p /tmp/opencode/quickshell
```

### Bar style

Two styles are available:

| Style | Look |
| --- | --- |
| `strip` | a translucent band flush with the screen edge (the default) |
| `pill` | a floating bar with rounded corners |

```bash
qs ipc call bar toggleStyle     # pill <-> strip
qs ipc call bar setStyle strip   # explicit
qs ipc call bar style            # which one is active
```

The style lives in `~/.config/quickshell/bar.conf`:

```json
{
  "style": "strip"
}
```

The shape is the only choice: the colors come from the theme, and the
translucency of the strip is a constant, not a setting. The bar has to stay
readable over any wallpaper, and a wallpaper has no say in how strong the
scrim under it is.

Edit the file and the bar picks the change up on its own.
