import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons as Commons
import "Model.js" as Model

// Opens a routine's apps and keeps track of it:
// - skips apps that already have a window open (unless forced),
// - starts them one at a time when asked to, so login doesn't choke,
// - watches each app's first window and moves it to its workspace when the
//   app handed the launch to an instance that was already running,
// - moves a workspace to its monitor once it has a window,
// - and when it's done, shows ✓ on the bar and one notification.
// It also closes the routine's windows to end the day.
Item {
  id: root

  // The plugin's Commons.Translations, for the notification text.
  property var catalog: null
  readonly property alias apps: appIndex

  // The live run, which the bar icon follows.
  property bool running: false
  property int total: 0
  property int done: 0
  property bool justFinished: false

  property var queue: []
  property var waiting: []
  property var launchedNames: []
  property var movedNames: []
  property var skippedNames: []
  property var monitors: ({})
  property var monitorsDone: ({})
  // Apps that showed a window keep sending their next windows (a splash, then
  // the main one) to the same workspace for a while: lowercased class -> workspace.
  property var follow: ({})
  readonly property bool watching: running || Object.keys(follow).length > 0
  property var missingNames: []
  property int afterStart: 0
  property int intervalMs: 0

  AppIndex { id: appIndex }

  // The window list fills in once something asks for it; don't rely on
  // another part of the shell having done so.
  Component.onCompleted: {
    Hyprland.refreshToplevels()
    // The routine may have been set before arrange was: its change handler
    // then skipped the first pass.
    if (root.arrange) {
      root.arrangeAll = true
      arrangeTimer.restart()
    }
  }

  // The command of the installed app a window belongs to, found the way
  // Omarchy's dock does it, so a window whose class differs from what its
  // command suggests (gnome-disks opens org.gnome.DiskUtility) still matches.
  function entryCommandFor(appId) {
    var entry = appId ? DesktopEntries.heuristicLookup(appId) : null
    if (!entry) return ""
    var cmd = Model.stripFieldCodes(entry.execString)
    if (cmd !== "" && entry.runInTerminal) cmd = "xdg-terminal-exec " + cmd
    return cmd
  }

  // A window's class: its Wayland app id, or what Hyprland reports.
  function appIdOf(toplevel) {
    var w = toplevel ? toplevel.wayland : null
    if (w && w.appId) return String(w.appId)
    var ipc = toplevel ? toplevel.lastIpcObject : null
    return ipc && ipc["class"] ? String(ipc["class"]) : ""
  }

  // The open windows as a set: each class, lowercased, and "cmd:<command>"
  // for the installed app each belongs to. Updates as windows come and go.
  readonly property var openSet: {
    var ids = []
    var commands = []
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < list.length; i++) {
      var appId = root.appIdOf(list[i])
      if (appId === "") continue
      ids.push(appId)
      var cmd = root.entryCommandFor(appId)
      if (cmd !== "") commands.push(cmd)
    }
    var set = Model.classSet(ids)
    for (var j = 0; j < commands.length; j++) set["cmd:" + commands[j]] = true
    return set
  }

  function isAppOpen(app) {
    if (!app) return false
    return Model.isOpen(appIndex.classFor(app), root.openSet) || root.openSet["cmd:" + app.cmd] === true
  }

  function openCount(config) {
    var n = 0
    for (var i = 0; i < config.workspaces.length; i++) {
      var apps = config.workspaces[i].apps
      for (var j = 0; j < apps.length; j++) if (root.isAppOpen(apps[j])) n++
    }
    return n
  }

  function names(jobs) {
    var out = []
    for (var i = 0; i < jobs.length; i++) out.push(jobs[i].name)
    return out
  }

  // Every monitor has workspaces 1-10 of its own, which Hyprland numbers in a
  // block of ten per monitor (see Model.SLOTS). Connector -> block, from the
  // file Hyprland keeps them in, the one the bar reads too.
  property var blocks: ({})

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.blocks = Model.parseMonitorBlocks(text())
    onLoadFailed: root.blocks = ({})
  }

  // The block of the monitor a workspace goes to: the one it names, if that's
  // plugged in, or else the focused one, as Super + 1-0 does.
  function blockFor(monitor) {
    var target = null
    var list = Hyprland.monitors ? Hyprland.monitors.values : []
    for (var i = 0; i < list.length; i++) {
      if (monitor && list[i].name === monitor) target = list[i]
    }
    if (!target) target = Hyprland.focusedMonitor
    var name = target ? String(target.name) : ""
    if (root.blocks[name] !== undefined) return root.blocks[name]
    // Until Hyprland has written the file, the workspace a monitor shows is in
    // its own block.
    return Model.blockOfId(target && target.activeWorkspace ? target.activeWorkspace.id : 0)
  }

  // Launches what scope names (everything, a workspace, or one app) with the
  // widget's settings. force opens it even if a window of it is already open.
  // The routine's workspace numbers are the ones the bar shows, so each lands
  // in its monitor's block: workspace 1 is 41 on a monitor whose block is 4.
  function launchScope(config, settings, scope, force) {
    var plan = Model.launchPlan(config, scope)
    for (var i = 0; i < plan.length; i++) plan[i].cls = appIndex.classFor({ cls: plan[i].cls, cmd: plan[i].cmd })
    var placed = Model.placePlan(plan, config, root.blockFor)
    var options = Model.launchOptions(settings)
    options.skipOpen = !force
    options.monitors = placed.monitors
    options.afterStart = Model.hyprlandWorkspace(options.afterStart, root.blockFor(""))
    return root.launch(placed.plan, options)
  }

  function launch(plan, options) {
    if (root.running || !plan || plan.length === 0) return false
    var opts = options || {}
    var split = { launch: [], skipped: [] }
    for (var p = 0; p < plan.length; p++) {
      if (opts.skipOpen && root.isAppOpen({ cls: plan[p].cls, cmd: plan[p].cmd })) split.skipped.push(plan[p])
      else split.launch.push(plan[p])
    }
    root.skippedNames = root.names(split.skipped)
    root.launchedNames = []
    root.movedNames = []
    root.waiting = []
    root.monitors = opts.monitors || ({})
    root.monitorsDone = ({})
    root.missingNames = []
    root.afterStart = opts.afterStart || 0
    root.total = split.launch.length
    root.done = 0
    root.queue = split.launch.slice()
    if (root.queue.length === 0) {
      root.finish()
      return true
    }
    root.running = true
    root.intervalMs = opts.oneAtATime ? Math.max(0, opts.intervalMs) : 0
    if (root.intervalMs > 0) {
      root.startNext()
      if (root.queue.length > 0) stepTimer.start()
    } else {
      while (root.queue.length > 0) root.startNext()
    }
    return true
  }

  function startNext() {
    if (root.queue.length === 0) return
    var job = root.queue[0]
    root.queue = root.queue.slice(1)
    var arg = Model.dispatchArg(job.cmd, job.workspaceId)
    if (arg !== "") Hyprland.dispatch(arg)
    root.launchedNames = root.launchedNames.concat([job.name])
    if (job.cls) root.waiting = root.waiting.concat([job])
    else root.done++
    // Windows that never show up (a failed launch, an app that only talks to
    // an instance elsewhere) end the run after a while anyway.
    if (root.queue.length === 0) deadline.restart()
    root.checkDone()
  }

  function checkDone() {
    if (root.running && root.queue.length === 0 && root.waiting.length === 0) root.finish()
  }

  // A workspace that belongs on a monitor goes there once it has a window.
  function placeWorkspace(name) {
    var monitor = root.monitors[name]
    if (!monitor || root.monitorsDone[name]) return
    var arg = Model.moveWorkspaceArg(name, monitor)
    if (arg === "") return
    var next = ({})
    for (var k in root.monitorsDone) next[k] = root.monitorsDone[k]
    next[name] = true
    root.monitorsDone = next
    Hyprland.dispatch(arg)
  }

  // Sends a window to its workspace when it opened elsewhere; true if moved.
  function sendTo(win, workspaceId) {
    if (String(workspaceId) === win.workspace) return false
    var arg = Model.moveWindowArg(win.address, workspaceId)
    if (arg === "") return false
    Hyprland.dispatch(arg)
    root.placeWorkspace(String(workspaceId))
    return true
  }

  function windowOpened(data) {
    var win = Model.parseOpenWindow(data)
    if (!win) return
    root.placeWorkspace(win.workspace)
    var cls = win.cls.toLowerCase()
    var entryCmd = root.entryCommandFor(win.cls)
    for (var i = 0; i < root.waiting.length; i++) {
      var job = root.waiting[i]
      if (job.cls.toLowerCase() !== cls && (entryCmd === "" || job.cmd !== entryCmd)) continue
      root.waiting = root.waiting.slice(0, i).concat(root.waiting.slice(i + 1))
      if (root.sendTo(win, job.workspaceId)) root.movedNames = root.movedNames.concat([job.name])
      var next = ({})
      for (var k in root.follow) next[k] = root.follow[k]
      next[cls] = job.workspaceId
      root.follow = next
      followTimer.restart()
      root.done++
      root.checkDone()
      return
    }
    if (root.follow[cls] !== undefined) root.sendTo(win, root.follow[cls])
  }

  Connections {
    target: Hyprland
    enabled: root.watching
    function onRawEvent(event) {
      if (event && String(event.name) === "openwindow") root.windowOpened(String(event.data))
    }
  }

  Timer {
    id: stepTimer
    interval: Math.max(1, root.intervalMs)
    repeat: true
    onTriggered: {
      root.startNext()
      if (root.queue.length === 0) stop()
    }
  }

  // Long enough for a Java app in a Flatpak sandbox to show its first window.
  Timer {
    id: deadline
    interval: 45000
    onTriggered: if (root.running) root.finish()
  }

  Timer {
    id: followTimer
    interval: 30000
    onTriggered: root.follow = ({})
  }

  Timer {
    id: finishedTimer
    interval: 2000
    onTriggered: root.justFinished = false
  }

  function finish() {
    stepTimer.stop()
    deadline.stop()
    // Apps still without a window when time ran out: say so, their command
    // may be wrong (not installed, a typo).
    root.missingNames = root.names(root.waiting)
    root.running = false
    root.queue = []
    root.waiting = []
    root.notify()
    var opened = root.launchedNames.length - root.missingNames.length
    if (opened > 0 && root.afterStart) {
      var focus = Model.focusWorkspaceArg(root.afterStart)
      if (focus !== "") Hyprland.dispatch(focus)
    }
    root.justFinished = opened > 0
    if (root.justFinished) finishedTimer.restart()
  }

  function notify() {
    if (!root.catalog) return
    var launched = root.launchedNames.length
    var opened = launched - root.missingNames.length
    var title = opened > 0 ? Model.fill(root.catalog.tn("notify.opened", opened), Commons.I18n.formatNumber(opened))
      : launched > 0 ? root.catalog.t("notify.failed")
      : root.catalog.t("notify.nothing")
    var lines = []
    if (root.movedNames.length > 0) lines.push(Model.fill(root.catalog.t("notify.moved"), root.movedNames.join(", ")))
    if (root.skippedNames.length > 0) lines.push(Model.fill(root.catalog.t("notify.alreadyOpen"), root.skippedNames.join(", ")))
    if (root.missingNames.length > 0) lines.push(Model.fill(root.catalog.t("notify.noWindow"), root.missingNames.join(", ")))
    if (lines.length === 0 && launched > 0) lines.push(root.launchedNames.join(", "))
    Quickshell.execDetached(["omarchy-notification-send", "--app-name", "Omastart", "-g", "\u{F140B}",
      "--transient", title, lines.join("\n")])
  }

  // The routine's open windows: [{ address, name }], one per window.
  function openWindows(config) {
    var nameByClass = ({})
    var nameByCmd = ({})
    for (var i = 0; i < config.workspaces.length; i++) {
      var apps = config.workspaces[i].apps
      for (var j = 0; j < apps.length; j++) {
        var cls = appIndex.classFor(apps[j]).toLowerCase()
        if (cls !== "" && !nameByClass[cls]) nameByClass[cls] = apps[j].name
        if (!nameByCmd[apps[j].cmd]) nameByCmd[apps[j].cmd] = apps[j].name
      }
    }
    var out = []
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var k = 0; k < list.length; k++) {
      var appId = root.appIdOf(list[k])
      if (appId === "") continue
      var name = nameByClass[appId.toLowerCase()] || nameByCmd[root.entryCommandFor(appId)]
      if (name) out.push({ address: String(list[k].address || ""), name: name })
    }
    return out
  }

  // --- Keeping the routine's order on screen.
  //
  // Hyprland puts every new window on the right (or below), so an app that
  // opens late, or is reopened, lands after the others whatever the routine
  // says. When a routine app's window opens or moves to a workspace, this puts
  // that workspace's tiled windows in the routine's order (left to right, then
  // top to bottom) and gives an app its minWidth beside another window. Only
  // the service's launcher does it, so one shell arranges once.
  property bool arrange: false
  property var routine: null
  property var arrangePending: ({})
  // Every routine workspace, on the next pass: after the routine loads or
  // changes (an app moved up in the panel), so the screen follows it.
  property bool arrangeAll: false

  onRoutineChanged: {
    if (!root.arrange) return
    root.arrangeAll = true
    arrangeTimer.restart()
  }

  // Lowercased class or "cmd:<command>" -> { rank, minWidth } for each app of
  // the routine, rank being its place in the whole routine.
  function routineIndex() {
    var index = ({})
    var config = root.routine
    if (!config || !config.workspaces) return index
    var rank = 0
    for (var i = 0; i < config.workspaces.length; i++) {
      var apps = config.workspaces[i].apps
      for (var j = 0; j < apps.length; j++, rank++) {
        var info = { rank: rank, minWidth: apps[j].minWidth || 0 }
        var cls = appIndex.classFor(apps[j]).toLowerCase()
        if (cls !== "" && !index[cls]) index[cls] = info
        if (!index["cmd:" + apps[j].cmd]) index["cmd:" + apps[j].cmd] = info
      }
    }
    return index
  }

  function routineInfo(index, cls) {
    return index[String(cls).toLowerCase()] || index["cmd:" + root.entryCommandFor(cls)] || null
  }

  function classOfAddress(address) {
    var want = Model.hexAddress(address)
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < list.length; i++) {
      if (Model.hexAddress(list[i].address) === want) return root.appIdOf(list[i])
    }
    return ""
  }

  // Only the routine's workspaces are arranged: windows opened by hand on
  // any other keep the place Hyprland gave them.
  function arrangeSoon(workspace, cls) {
    if (!workspace || !cls || !Model.routineWorkspaceFor(root.routine, workspace)) return
    if (!root.routineInfo(root.routineIndex(), cls)) return
    var next = ({})
    for (var k in root.arrangePending) next[k] = true
    next[String(workspace)] = true
    root.arrangePending = next
    arrangeTimer.restart()
  }

  Connections {
    target: Hyprland
    enabled: root.arrange
    function onRawEvent(event) {
      if (!event) return
      var name = String(event.name)
      var parts = String(event.data).split(",")
      // openwindow: address,workspace,class,title
      if (name === "openwindow" && parts.length >= 3) root.arrangeSoon(parts[1], parts[2])
      // movewindowv2: address,workspace id,workspace name
      else if (name === "movewindowv2" && parts.length >= 3) root.arrangeSoon(parts[2], root.classOfAddress(parts[0]))
    }
  }

  // Lets the layout settle (and a launch's next windows arrive) first.
  Timer {
    id: arrangeTimer
    interval: 700
    onTriggered: if (!arrangeQuery.running) arrangeQuery.running = true
  }

  Process {
    id: arrangeQuery
    command: ["sh", "-c", "hyprctl -j clients; printf '\\036'; hyprctl -j workspaces"]
    stdout: StdioCollector {
      onStreamFinished: root.arrangeWith(text)
    }
  }

  function arrangeWith(output) {
    var pending = root.arrangePending
    var all = root.arrangeAll
    root.arrangePending = ({})
    root.arrangeAll = false
    var halves = String(output).split("\u001e")
    var clients = []
    var workspaces = []
    try {
      clients = JSON.parse(halves[0])
      workspaces = JSON.parse(halves[1] || "[]")
    } catch (e) {
      return
    }
    if (all) {
      for (var w = 0; w < workspaces.length; w++) {
        var wsName = String(workspaces[w].name)
        if (Model.routineWorkspaceFor(root.routine, wsName)) pending[wsName] = true
      }
    }
    var index = root.routineIndex()
    var rankOf = function(cls) { var info = root.routineInfo(index, cls); return info ? info.rank : -1 }
    var minWidthOf = function(cls) { var info = root.routineInfo(index, cls); return info ? info.minWidth : 0 }
    for (var name in pending) {
      // Swaps and widths are dwindle's; other layouts are left as they are.
      var layout = ""
      for (var i = 0; i < workspaces.length; i++) {
        if (String(workspaces[i].name) === name) layout = String(workspaces[i].tiledLayout || "")
      }
      if (layout !== "dwindle" || !Model.routineWorkspaceFor(root.routine, name)) continue
      var plan = Model.arrangePlan(Model.tiledWindows(clients, name), rankOf, minWidthOf)
      for (var s = 0; s < plan.swaps.length; s++) {
        var swap = Model.swapWindowsArg(plan.swaps[s][0], plan.swaps[s][1])
        if (swap !== "") Hyprland.dispatch(swap)
      }
      if (plan.resize) {
        var resize = Model.resizeWindowArg(plan.resize.address, plan.resize.width, plan.resize.height)
        if (resize !== "") Hyprland.dispatch(resize)
      }
    }
    // Something asked while this ran: go again.
    if (root.arrangeAll || Object.keys(root.arrangePending).length > 0) arrangeTimer.restart()
  }

  // Closes the routine's windows. Each app may still ask to save first.
  function endDay(config) {
    var windows = root.openWindows(config)
    var closed = 0
    for (var i = 0; i < windows.length; i++) {
      var arg = Model.closeWindowArg(windows[i].address)
      if (arg === "") continue
      Hyprland.dispatch(arg)
      closed++
    }
    return closed
  }
}
