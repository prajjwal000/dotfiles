import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.components

Scope {
  id: root
  property var theme: DefaultTheme {}
  property string font: "JetBrainsMono Nerd Font Propo"

  IpcHandler {
    target: "lockscreen"

    function toggle(): void {
      if (picker.visible) {
        picker.close();
        return;
      }
      if (LockscreenService.themes.length === 0) LockscreenService.rescan();
      picker.open();
    }

    // Use a lockscreen theme as the SDDM greeter theme as well. This needs
    // root, so it asks for a password (once).
    function greeter(name: string): void {
      LockscreenService.applyGreeter(name);
    }

    // Apply a theme by name, without going through the picker.
    function apply(name: string): void {
      LockscreenService.setTheme(name);
    }

    // Apply the theme that is currently in the middle of the picker.
    function pick(): void {
      picker.activateCurrent();
    }

    // How many themes the picker found.
    function count(): int {
      return LockscreenService.themes.length;
    }
  }

  // qylock themes, with their animated preview from the qylock Assets folder.
  // Only real GIFs are animated; everything else falls back to a still.
  property var pickerModel: {
    const list = [];
    const names = LockscreenService.themes;
    for (let i = 0; i < names.length; i++) {
      const name = names[i];
      const gif = LockscreenService.gifFor(name);
      const still = LockscreenService.stillFor(name);
      list.push({
        "path": gif !== "" ? gif : still,
        "label": name,
        "sublabel": name === LockscreenService.currentTheme ? "active" : "",
        "animated": gif !== "",
        "themeName": name
      });
    }
    return list;
  }

  Carousel {
    id: picker
    theme: root.theme
    font: root.font
    title: "LOCKSCREEN THEMES"
    hint: "qylock themes"
    emptyText: "no qylock themes found - run `mise bootstrap` to clone them"
    model: root.pickerModel

    onSelected: item => {
      if (item && item.themeName)
        LockscreenService.setTheme(item.themeName);
    }
  }
}
