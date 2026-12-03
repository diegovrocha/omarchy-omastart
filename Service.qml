import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// One instance for the whole shell, whatever the number of monitors (the bar
// widget has one copy per monitor). It owns what must happen once: what to do
// after login, the launcher every monitor's icon follows, and the IPC target:
//   omarchy-shell io.github.diegovrocha.omastart launch
Item {
  id: root

  // Injected by omarchy-shell: this plugin's scoped shell API.
  property var shell: null

  readonly property string pluginId: "io.github.diegovrocha.omastart"
  readonly property string promptStatePath: Quickshell.env("HOME") + "/.local/state/omarchy/settings/omastart_last_prompt.txt"

  // The bar widgets reach these through bar.shell.serviceFor().
  property alias launcher: engine
  property alias config: store.config

  // Login runs once per boot: the boot id it last ran for is kept on disk,
  // so shell restarts and plugin reloads don't bring it back.
  property string bootId: ""
  property bool bootIdLoaded: false
  property string lastPromptedBootId: ""
  property bool promptStateLoaded: false
  property bool promptHandled: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  ConfigStore { id: store }

  EntrySettings { id: entry; pluginId: root.pluginId }

  Launcher {
    id: engine
    catalog: strings
    // One per shell: the bar's copies only count what's open.
    arrange: true
    routine: store.config
  }

  FileView {
    path: "/proc/sys/kernel/random/boot_id"
    printErrors: false
    onLoaded: {
      root.bootId = text().trim()
      root.bootIdLoaded = true
    }
    onLoadFailed: root.bootIdLoaded = true
  }

  FileView {
    id: promptStateFile
    path: root.promptStatePath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      root.lastPromptedBootId = text().trim()
      root.promptStateLoaded = true
    }
    onLoadFailed: root.promptStateLoaded = true
  }

  // A few seconds after login, so the notification daemon and the rest of the
  // session are up; retried until the files above have been read.
  Timer {
    interval: 3000
    repeat: true
    running: !root.promptHandled
    onTriggered: root.afterLogin()
  }

  function afterLogin() {
    if (root.promptHandled) return
    if (!root.bootIdLoaded || !root.promptStateLoaded || !store.loaded || !entry.loaded) return
    root.promptHandled = true
    if (root.bootId === "" || root.bootId === root.lastPromptedBootId) return
    root.lastPromptedBootId = root.bootId
    promptStateFile.setText(root.bootId + "\n")
    if (!Model.hasAnyApps(store.config)) return
    var mode = Model.loginMode(entry.settings, store.config.promptOnLogin, new Date())
    if (mode === "ask") root.sendPrompt()
    else if (mode === "start") root.launchScope(null, false)
  }

  function workspaceTitle(ws) {
    return ws.label !== "" ? ws.label : Model.fill(strings.t("workspace.untitled"), Commons.I18n.formatNumber(ws.id))
  }

  // The panel's greeting for now: part of the day and how much is open.
  function greeting() {
    var total = Model.appCount(store.config)
    var state = Model.openState(engine.openCount(store.config), total)
    if (state === "empty") return strings.t("hero.title")
    return strings.t("greet." + Model.dayPart(new Date().getHours()) + "." + state)
  }

  function sendPrompt() {
    var config = store.config
    var apps = Model.appCount(config)
    if (apps === 0) return false
    var spaces = Model.workspacesWithApps(config)
    var titles = []
    for (var i = 0; i < config.workspaces.length; i++) {
      if (config.workspaces[i].apps.length > 0) titles.push(root.workspaceTitle(config.workspaces[i]))
    }
    var body = Model.fill(strings.t("notify.body"),
      Model.fill(strings.tn("hero.apps", apps), Commons.I18n.formatNumber(apps)),
      Model.fill(strings.tn("hero.workspaces", spaces), Commons.I18n.formatNumber(spaces)),
      titles.join(", "))
    // Button words are fixed literals; only the headline and body carry the
    // user's own text, and those are single arguments.
    Quickshell.execDetached(["omarchy-notification-send", "--app-name", "Omastart", "-g", "\u{F140B}",
      "--sticky", "--transient", root.greeting(), body,
      "--action", strings.t("notify.start"), "omarchy-shell", "-q", root.pluginId, "launch",
      "--action", strings.t("notify.edit"), "omarchy-shell", "-q", root.pluginId, "open",
      "--action", strings.t("notify.notToday"), "true"])
    return true
  }

  // For the bar widgets and IPC: launch with the widget's options from shell.json.
  function launchScope(scope, force) {
    if (!store.loaded) return "not ready"
    if (engine.running) return "already running"
    return engine.launchScope(store.config, entry.settings, scope, force === true) ? "ok" : "nothing to launch"
  }

  function endDay() {
    if (!store.loaded) return 0
    return engine.endDay(store.config)
  }

  function callShell(name) {
    if (!root.shell || typeof root.shell[name] !== "function") return false
    return root.shell[name](root.pluginId) === true
  }

  ShellIpc {
    target: root.pluginId

    // The panel opens on the focused monitor's bar.
    function open(): void { root.callShell("summon") }
    function close(): void { root.callShell("hide") }
    function toggle(): void { root.callShell("toggle") }
    // Opens what isn't open yet.
    function launch(): string { return root.launchScope(null, false) }
    function launchWorkspace(workspace: int): string { return root.launchScope({ workspaceId: workspace }, false) }
    function endDay(): string { return "closed " + root.endDay() }
    function prompt(): string { return root.sendPrompt() ? "ok" : "no apps configured" }
  }
}
