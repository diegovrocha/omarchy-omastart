import QtQuick
import Quickshell
import "Model.js" as Model

// The installed apps, from their desktop entries (what Omarchy's menu and
// dock list), and the window class each configured app opens.
Item {
  id: root

  readonly property var entries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var e = values[i]
      if (!e || e.noDisplay) continue
      var cmd = Model.stripFieldCodes(e.execString)
      if (cmd === "") continue
      if (e.runInTerminal) cmd = "xdg-terminal-exec " + cmd
      var keywords = ""
      try { keywords = Array.prototype.join.call(e.keywords || [], " ") } catch (err) { keywords = "" }
      out.push({
        id: String(e.id || ""),
        name: String(e.name || e.id || ""),
        generic: String(e.genericName || ""),
        keywords: keywords,
        icon: String(e.icon || ""),
        cmd: cmd,
        cls: String(e.startupClass || "")
      })
    }
    out.sort(function(a, b) { return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1 })
    return out
  }

  // A desktop entry's command -> the window class it declares.
  readonly property var classByCommand: {
    var map = ({})
    for (var i = 0; i < root.entries.length; i++) {
      if (root.entries[i].cls !== "") map[root.entries[i].cmd] = root.entries[i].cls
    }
    return map
  }

  // The class an app's windows have: its own, its desktop entry's, or a guess
  // from the command.
  function classFor(app) {
    if (!app) return ""
    var own = app.cls !== undefined ? app.cls : app["class"]
    if (own) return String(own)
    var declared = root.classByCommand[app.cmd]
    return declared ? declared : Model.guessClass(app.cmd)
  }

  function search(query, limit) {
    return Model.searchApps(root.entries, query, limit)
  }

  // An icon name or path as an image source, or "" when the theme has none.
  function iconSource(icon) {
    var name = String(icon || "")
    if (name === "") return ""
    if (name.indexOf("/") === 0) return "file://" + name
    return Quickshell.iconPath(name, true)
  }
}
