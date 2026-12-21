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
│   ├── components/      # shared pieces (the carousel, launcher theme adapter)
│   ├── bar/             # bar (pill | strip style, clock, network picker)
│   ├── wallpaper/       # wallpaper picker (images + video wallpapers)
│   └── app-launcher/    # launcher (apps, clipboard, opacity, calculator)
├── hypr/                # → ~/.config/hypr
├── ghostty/             # → ~/.config/ghostty
└── fish/                # → ~/.config/fish
Pictures/Wallpapers/     # → ~/Pictures/Wallpapers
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
is built in the background and only when something is missing.

### The theme picker

The picker has two modes: **preset** (one of the 27 palettes) and **wallpaper**
(the palette is generated from the current wallpaper with matugen).

In wallpaper mode it shows the wallpaper the palette was made from, with two
buttons: **change** opens the wallpaper carousel, and **regenerate** rebuilds
the palette from the current wallpaper.

Picking a wallpaper always regenerates the palette when the mode is
`wallpaper` - there is nothing to press afterwards.

### IPC

```bash
qs ipc call theme toggle                 # the theme picker
qs ipc call theme setMode wallpaper      # palette from the wallpaper (matugen)
qs ipc call theme setMode preset         # palette from a preset
qs ipc call theme setTheme 3             # the 4th preset
qs ipc call theme regenerate             # rebuild the palette from the wallpaper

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
hyprctl eval "hl.env('QS_CONFIG_PATH', '/tmp/opencode/quickshell')"   # for the keybinds
```

### Bar style

Two styles are available:

| Style | Look |
| --- | --- |
| `pill` | a rounded bar that floats above the content (the default) |
| `strip` | 43pr's default: the band runs along the screen edge and its ends flare into the screen corners |

```bash
qs ipc call bar toggleStyle     # pill <-> strip
qs ipc call bar setStyle strip   # explicit
qs ipc call bar style            # which one is active
```

The style and its look live in `~/.config/quickshell/bar-state.json`:

```json
{
  "style": "strip",
  "bgOpacity": 0.45,
  "darken": 0.45,
  "border": true,
  "borderOpacity": 0.3
}
```

The strip is a plain band flush with the screen edge - no flares, no gaps at
the corners. `darken` is the scrim: in wallpaper mode the theme's background
*is* the wallpaper's own colour, so the bar would disappear into the wallpaper
without it. The bar stays translucent either way.

Edit the file and the bar picks the change up on its own.
