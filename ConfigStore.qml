import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// The saved config, shared through the file: the service and each monitor's
// widget hold their own store and pick up each other's saves from disk.
Item {
  id: root

  readonly property string directory: Quickshell.env("HOME") + "/.local/state/omarchy/settings"
  readonly property string path: directory + "/omastart.json"

  property var config: Model.emptyConfig()
  property bool loaded: false
  // The file exists but is not valid JSON: show it and never overwrite it.
  property bool loadError: false

  function save(next) {
    if (root.loadError) return false
    root.config = Model.normalize(next)
    file.setText(Model.serializeConfig(root.config))
    return true
  }

  FileView {
    id: file
    path: root.path
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var parsed = Model.parseConfig(text())
      root.loadError = parsed === null
      root.config = parsed === null ? Model.emptyConfig() : parsed
      root.loaded = true
    }
    // No file yet (first run): make sure its folder exists before the first save.
    onLoadFailed: {
      Quickshell.execDetached(["mkdir", "-p", root.directory])
      root.loadError = false
      root.config = Model.emptyConfig()
      root.loaded = true
    }
  }
}
