import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.components
import "../theme-switcher"

Scope {
  id: root
  property var theme: Theme
  property string font: "JetBrainsMono Nerd Font Propo"

  IpcHandler {
    target: "wallpaper"

    function toggle(): void {
      if (picker.visible) {
        picker.close();
        return;
      }
      if (WallpaperService.wallpapers.length === 0) WallpaperService.rescan();
      picker.open();
    }

    // Apply a wallpaper without going through the picker.
    function apply(path: string): void {
      if (path !== "") WallpaperService.setWallpaper(path);
    }

    // Switch to another wallpaper folder ("" is the root folder).
    function setCategory(name: string): void {
      WallpaperService.setCategory(name);
    }

    // Apply the wallpaper that is currently in the middle of the picker.
    function pick(): void {
      picker.activateCurrent();
    }
  }

  // Model for the carousel. Videos have no still image, so they are shown
  // as a labelled tile and played with mpvpaper when picked.
  // The thumbnail is used when it exists: the wallpapers are 4K and would
  // take a moment to decode.
  property var pickerModel: {
    // thumbsReady is read so the model is rebuilt when the cache is done
    const ready = WallpaperService.thumbsReady;
    const list = [];
    const paths = WallpaperService.wallpapers;
    for (let i = 0; i < paths.length; i++) {
      const p = paths[i];
      const name = p.split("/").pop();
      const isVideo = /\.(mp4|mkv|webm|mov)$/i.test(p);
      list.push({
        "path": p,
        "thumb": WallpaperService.thumbFor(p),
        "label": name,
        "sublabel": isVideo ? "video wallpaper" : "",
        "videoPath": p,
        "isVideo": isVideo
      });
    }
    return list;
  }

  Connections {
    target: WallpaperService
    function onOpenPicker() {
      if (WallpaperService.wallpapers.length === 0) WallpaperService.rescan();
      picker.open();
    }
  }

  Carousel {
    id: picker
    theme: root.theme
    font: root.font
    title: "WALLPAPERS"
    model: root.pickerModel
    categories: WallpaperService.categories
    category: WallpaperService.category

    onCategoryPicked: name => WallpaperService.setCategory(name)

    onSelected: item => {
      if (item && item.videoPath)
        WallpaperService.setWallpaper(item.videoPath);
    }
  }
}
