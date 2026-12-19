pragma Singleton

import Quickshell
import QtQuick

Singleton {
  id: root

  property bool showSeconds: true
  property bool showDate: true

  readonly property string timeString: {
    Qt.formatDateTime(clock.date, "hh:mm")
  }

  readonly property string dateString: {
    Qt.formatDateTime(clock.date, "ddd MMM d")
  }

  // 43PR-style clock: bold hour:minute, seconds at a smaller size.
  readonly property string richTime: {
    const d = clock.date;
    const pad = n => String(n).padStart(2, "0");
    let t = "<b>" + pad(d.getHours()) + ":" + pad(d.getMinutes()) + "</b>";
    if (root.showSeconds)
      t += ":<span style='font-size:10px; font-weight:normal'>" + pad(d.getSeconds()) + "</span>";
    return t;
  }

  readonly property string richDate: {
    Qt.formatDateTime(clock.date, "ddd, MMM d")
  }

  SystemClock {
    id: clock
    precision: SystemClock.Seconds
  }
}
