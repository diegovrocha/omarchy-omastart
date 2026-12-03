import QtQuick
import Quickshell
import Quickshell.Io

// The widget's options as the service sees them: its entry in the bar layout
// of ~/.config/omarchy/shell.json, minus the id. The bar hands the widget the
// same object as `settings`; the service has no bar entry, so it reads the file.
Item {
  id: root

  property string pluginId: ""
  readonly property string path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/shell.json"
  property var settings: ({})
  property bool loaded: false

  function entryFrom(text) {
    var parsed
    try {
      parsed = JSON.parse(String(text || ""))
    } catch (e) {
      return ({})
    }
    var layout = parsed && parsed.bar && parsed.bar.layout
    if (!layout || typeof layout !== "object") return ({})
    for (var section in layout) {
      var entries = layout[section]
      if (!Array.isArray(entries)) continue
      for (var i = 0; i < entries.length; i++) {
        var entry = entries[i]
        if (entry && typeof entry === "object" && entry.id === root.pluginId) {
          var copy = ({})
          for (var key in entry) if (key !== "id") copy[key] = entry[key]
          return copy
        }
      }
    }
    return ({})
  }

  FileView {
    path: root.path
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.settings = root.entryFrom(text())
      root.loaded = true
    }
    onLoadFailed: {
      root.settings = ({})
      root.loaded = true
    }
  }
}
