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
  }

  // qylock themes, with their animated preview from the qylock Assets folder
  property var pickerModel: {
    const list = [];
    const names = LockscreenService.themes;
    for (let i = 0; i < names.length; i++) {
      const name = names[i];
      list.push({
        "path": LockscreenService.getPreviewPath(name),
        "label": name,
        "sublabel": name === LockscreenService.currentTheme ? "active" : "",
        "animated": true,
        "themeName": name
      });
    }
    return list;
  }

  TilePicker {
    id: picker
    theme: root.theme
    font: root.font
    title: "LOCKSCREEN THEMES"
    hint: "qylock themes"
    model: root.pickerModel
    columns: 3
    tileWidth: 320
    tileHeight: 200

    onSelected: item => {
      if (item && item.themeName)
        LockscreenService.setTheme(item.themeName);
    }
  }
}
