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
| services | enables `sddm.service` at boot (never starts it during setup), starts `NetworkManager` |
| repos | clones `Darkkal44/qylock` → lockscreen themes + SDDM theme |
| dotfiles | copies `nvim`, `quickshell`, `hypr`, `ghostty`, `fish`, `Pictures/Wallpapers` into place |
| task | wires the qylock lockscreen themes and the SDDM theme |

Re-run it any time:

```bash
mise bootstrap --only dotfiles --yes    # refresh the user configs
mise bootstrap --update --yes           # refresh packages + repos too
```

> **The greeter theme is applied by the `files` step**, so `--only dotfiles`
> does not touch it. Run `mise bootstrap files apply --yes` (or a full
> `mise bootstrap`) once after changing `sddm/theme.conf`, then log out to
> pick the theme up — SDDM only reads its configuration when it starts.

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
| `Super + W` | wallpaper picker (3D carousel, videos become live wallpapers) |
| `Super + T` | theme picker (wallpaper-generated or a preset) |
| `Super + L` | lockscreen theme picker (qylock themes) |
| `Super + Alt + L` | lock the screen |
| `Super + B` | show/hide the bar |

Right-click the network icon in the bar to pick a Wi-Fi network; left-click
toggles the Wi-Fi radio.

### The wallpaper / lockscreen picker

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

qs ipc call lockscreen toggle            # the lockscreen carousel
qs ipc call lockscreen pick              # apply the theme in the middle
qs ipc call lockscreen apply clockwork/orbital
qs ipc call lockscreen greeter pixel-night-city   # also use it as the SDDM theme

qs ipc call bar toggle
qs ipc call bar toggleStyle              # pill <-> strip
qs ipc call bar setStyle strip
```

Picking a lockscreen theme changes the lock screen **and** the SDDM greeter.
The greeter runs as root and cannot read inside a user home, so the theme has
to be installed in `/usr/share/sddm/themes` - that needs root, so it goes
through the polkit agent. It is a single password dialog (the agent
remembers the authorisation for a while, so picking a few themes in a row does
not ask again).

### The SDDM greeter theme

```bash
# installed by the bootstrap task (sudo asks for the password in the terminal)
sudo ~/.local/bin/apply-greeter-theme pixel-night-city ~/.local/share/qylock/themes/pixel-night-city
```

The helper installs the theme and writes `/etc/sddm.conf.d/theme.conf` (and
`/etc/sddm.conf`, which wins over the drop-in).

The bootstrap task runs it with `sudo`, so the password is asked for in the
terminal the bootstrap runs in. If it did not go through, the task prints the
command to run by hand instead of failing quietly. The theme name can be
overridden with `GREETER_THEME=... mise bootstrap`.

The lockscreen picker uses the same helper through `pkexec` instead: the
shell has no terminal, so the polkit agent shows the one password dialog.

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
| `43pr` | 43pr's default "strip": the band runs along the screen edge and its ends flare into the screen corners |

```bash
qs ipc call bar toggleStyle     # pill <-> 43pr
qs ipc call bar setStyle 43pr   # explicit
```

The style and its look live in `~/.config/quickshell/bar-state.json`:

```json
{
  "style": "43pr",
  "bgOpacity": 0.45,
  "border": true,
  "borderOpacity": 0.3,
  "flare": 14,
  "radius": 11
}
```

Edit the file and the bar picks the change up on its own.
