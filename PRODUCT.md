# Product

<!-- impeccable:product-schema 1 -->

## Platform

linux-desktop

## Users

Primary: the repo owner, using this as the daily-driver desktop on a personal Arch + Hyprland machine, and rebuilding it on a fresh machine with one bootstrap command. Secondary: other Arch/Hyprland users who want to adopt the same setup. The shell is used from the keyboard and pointer in a live Wayland session.

## Product Purpose

One-click, declaratively described setup for an Arch-based Hyprland desktop, plus the Quickshell (QML) desktop shell that runs on it: bar, launcher, wallpaper picker, theme picker, notifications, media control, and OSD. Success means a fresh machine can be bootstrapped to the same desktop and the user's themes, wallpaper, and bar style come back the way they were left.

## Positioning

A declarative machine definition and a purpose-built QML shell share one semantic palette: the palette is either generated from the current wallpaper (matugen) or chosen from presets, then applied live in the shell and pushed to Hyprland without a restart. Wallpaper curation (images and videos), live wallpaper-derived theming, and reproducible one-command setup live in the same repository.

## Operating Context

- Arch Linux with Hyprland (0.57+ Lua config), Quickshell, SDDM, Ghostty, Fish, Neovim.
- `mise` is a one-shot bootstrap tool; after setup it is not needed in the session. The dotfiles are copied into place (`~/.config/*`, `~/Pictures/Wallpapers`).
- External tools the shell relies on: matugen, awww, mpvpaper, ffmpeg, cliphist, wl-clipboard, playerctl, brightnessctl, NetworkManager.
- Runtime state lives in the shell's own config dir (`~/.config/quickshell/`): `theme.conf` (theme state), `wallpaper.conf`, `bar.conf`, `launcher.conf` (launcher settings + usage history/counts/calc history); the generated Hyprland module is `~/.config/hypr/theme-borders.lua`.
- IPC is performed with `qs ipc call <target> <method>`; `QS_CONFIG_PATH` / `QS_CONFIG_DIR` support staged copies for testing.

## Capabilities and Constraints

- **Bootstrap:** `mise/config.toml` declares packages, services (SDDM enabled but never started during setup), copied dotfiles, and the Hyprland scroll-overview plugin.
- **Theme engine (`theme-switcher/Theme.qml`):** singleton with one semantic palette of fourteen roles (`bg`, `surface`, `fg`, `accent`, `border`, `ok`, …), always merged onto a complete default; preset palettes in `presets.json`; wallpaper palettes generated with matugen; light/dark appearance inferred from the background luminance; consumed live by Quickshell in memory and by Hyprland through the watched `~/.config/hypr/theme-borders.lua` module the engine writes. The palette is a pure function of its source, so the same wallpaper always yields the same palette.
- **Hyprland theme (`hyprland.lua` + `theme-borders.lua`):** a required Lua module written by the engine and reloaded by Hyprland's config watcher, so the borders of the current theme apply live and survive a reload or a reboot; commenting out the `require` line falls back to plain border colors.
- **Wallpaper service (`wallpaper/WallpaperService.qml`):** owns `wallpaper.conf`, applies image/video wallpapers and restores the saved one at startup; the theme engine only follows `wallpaper.conf`.
- **Shell surfaces:** bar (pill or strip style, clock, network picker), app launcher (apps, clipboard, calculator), wallpaper carousel picker (3D strip, looping, category rail, ffmpeg thumbnail cache), theme picker (one list: wallpaper first, then the presets, with live desktop preview), notifications, media control, OSD.
- **Wallpapers:** image and video; videos become live wallpapers; 4K source images are handled through a 500px thumbnail cache under `~/.cache/quickshell/thumbs/`; nothing is decoded while the picker is closed.
- **Keybinds:** `Super + D` launcher, `Super + W` wallpaper picker, `Super + T` theme picker, `Super + B` toggle bar.
- **Constraints confirmed by the owner:** 43PR is no longer a binding reference; its ported semantics and styles are existing behavior, not an authority future work must preserve.
- **Undecided:** packaging/support expectations for other users; formal accessibility requirements; visual direction (belongs to future design work, not recorded here).

## Brand Commitments

No formal brand identity, logo, or voice has been confirmed. The project is currently named "dotfiles" in the repository; the 43PR lineage is explicitly not binding.

## Evidence on Hand

- `README.md` — operational documentation, keybinds, IPC reference, layout, theme-engine and bar-style notes.
- `.config/quickshell/` — working QML shell (`shell.qml`, `Theme.qml`, `Bar.qml`, `Carousel.qml`, pickers, launcher, notifications, OSD, `presets.json`, `colors/Colors.json`).
- `Pictures/Wallpapers/` — curated wallpaper collection, including `catppuccin/`, `gruvbox/`, and `misc/` folders.
- `.config/mise/config.toml`, `.config/hypr/hyprland.lua`, `.config/ghostty/`, `.config/fish/`, `.config/nvim/` — machine setup and user configs.
- No screenshots, testimonials, benchmarks, or press assets exist in the repository.

## Product Principles

1. Reproducible from one command; re-running bootstrap refreshes the machine without surprises.
2. One complete semantic palette drives every surface; no surface invents its own colors.
3. The desktop should return after reboot exactly as left (theme mode, preset, wallpaper, appearance, bar style).
4. Stay instant and unobtrusive: live theme changes without restart, decode nothing while a picker is closed, keep the bar readable over any wallpaper.
5. Keep shell behavior accessible through IPC and staging-friendly environment overrides so it can be tested without touching the live session.

## Accessibility & Inclusion

No formal accessibility standard or specific user need is confirmed. Existing behavior: appearance is inferred from background luminance, and the bar carries a scrim so it stays readable over wallpaper-derived backgrounds.
