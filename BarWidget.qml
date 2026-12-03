import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The bar icon and its keyboard-driven panel. The bar builds one copy per
// monitor; the plugin's Service answers IPC once and runs launches, so every
// copy's icon shows the same progress. Each copy reads and writes the same
// config file through its own ConfigStore.
Panel {
  id: root
  moduleName: "io.github.diegovrocha.omastart"
  manageIpc: false

  readonly property string pluginId: "io.github.diegovrocha.omastart"

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property var config: store.config
  readonly property bool loadError: store.loadError
  readonly property int appCount: Model.appCount(config)
  readonly property bool isEmpty: config.workspaces.length === 0

  // --- The service, and what is open.

  // Found through the bar's plugin API; until then (or under a replacement bar
  // that gives widgets no service) the local launcher runs launches itself.
  property QtObject service: null
  property int serviceTries: 0
  readonly property var runner: service && service.launcher ? service.launcher : localLauncher

  readonly property var openSet: localLauncher.openSet
  readonly property int openCount: localLauncher.openCount(config)
  readonly property int missingCount: Math.max(0, appCount - openCount)

  // --- Greeting: the hour, read when the panel opens and each minute it stays open.

  property int hourNow: new Date().getHours()
  readonly property string dayPart: Model.dayPart(hourNow)
  readonly property string routineState: Model.openState(openCount, appCount)
  readonly property bool windDown: (dayPart === "evening" || dayPart === "night") && openCount > 0
  readonly property string heroTitle: isEmpty || routineState === "empty" ? t("hero.title")
    : t("greet." + dayPart + "." + routineState)
  readonly property string heroMeta: loadError ? t("hero.loadError")
    : isEmpty ? t("hero.empty")
    : openCount > 0 ? fill(t("hero.summary"), fill(t("hero.openSummary"), num(openCount), num(appCount)), plural("hero.workspaces", config.workspaces.length))
    : fill(t("hero.summary"), plural("hero.apps", appCount), plural("hero.workspaces", config.workspaces.length))

  // The buttons under the hero. In the evening, with apps open, ending the
  // day comes first.
  readonly property var actions: buildActions(isEmpty, loadError, windDown, missingCount, openCount)

  // At login: the widget's "atLogin" in shell.json, else the 1.1 switch.
  readonly property string loginSetting: settings && typeof settings.atLogin === "string" ? settings.atLogin
    : (config.promptOnLogin === false ? "off" : "ask")
  readonly property bool loginOn: loginSetting === "ask" || loginSetting === "start"

  // --- Panel state. The editor's identity lives here; what is typed stays
  // in its fields, so typing never rebuilds the list.

  property int expandedId: 0
  property string cursorKey: "action:0"
  property string editorKind: ""       // "", "app" or "workspace"
  property int editorWorkspaceId: 0    // the workspace (or app's workspace) being edited; 0 = new
  property int editorIndex: -1         // the app being edited; -1 = new
  property var editorSeed: ({})
  property string editorError: ""
  property var pendingRemoval: null
  readonly property bool editing: editorKind !== ""
  // The cursor highlight steps aside while a form or the confirmation has the keys.
  readonly property bool cursorVisible: !editing && pendingRemoval === null

  readonly property var rows: buildRows(config, expandedId, editorKind, editorWorkspaceId, editorIndex, editorSeed)
  readonly property var cursorKeys: buildCursorKeys(rows, actions, isEmpty, editing, loadError)

  // Keys of the rows on screen before the latest change, so only rows that
  // just appeared (an expanded workspace's apps, a new app) animate in.
  property var knownKeys: ({})
  property bool rowsKnown: false

  readonly property Item listFlick: panel.loadedContent ? panel.loadedContent.listFlick : null
  readonly property Item listColumn: panel.loadedContent ? panel.loadedContent.listColumn : null

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  ConfigStore { id: store }

  Launcher { id: localLauncher; catalog: strings }

  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: !root.service && root.serviceTries < 30
    onTriggered: root.findService()
  }

  function findService() {
    root.serviceTries++
    var api = root.bar ? root.bar.shell : null
    var found = api && typeof api.serviceFor === "function" ? api.serviceFor(root.pluginId) : null
    if (found && found.launcher) root.service = found
  }

  Timer {
    interval: 60000
    repeat: true
    running: root.opened
    onTriggered: root.hourNow = new Date().getHours()
  }

  // Rows follow the mouse only when it moves, not when the panel opens or the
  // list scrolls under a pointer that stays still.
  PointerMoveGate {
    id: pointerGate
    referenceItem: panel.loadedContent
  }

  function pointerMoved(item, mouse) { return pointerGate.moved(item, mouse) }

  // --- Text helpers, called from bindings so a language switch re-renders.

  function t(key) { return strings.t(key) }
  function fill() { return Model.fill.apply(null, arguments) }
  function num(value) { return Commons.I18n.formatNumber(value) }
  function plural(key, count) { return Model.fill(strings.tn(key, count), root.num(count)) }
  function workspaceTitle(ws) {
    return ws.label !== "" ? ws.label : Model.fill(strings.t("workspace.untitled"), root.num(ws.id))
  }

  // --- Status for the rows.

  function isAppOpen(app) {
    return Model.isOpen(localLauncher.apps.classFor(app), root.openSet)
  }

  function workspaceOpenCount(workspaceId) {
    var ws = Model.findWorkspace(root.config, workspaceId)
    if (!ws) return 0
    var n = 0
    for (var i = 0; i < ws.apps.length; i++) if (root.isAppOpen(ws.apps[i])) n++
    return n
  }

  function iconSource(icon) { return localLauncher.apps.iconSource(icon) }
  function searchApps(query) { return localLauncher.apps.search(query, 6) }

  // --- Actions under the hero.

  function buildActions(empty, broken, wind, missing, open) {
    if (empty || broken) return []
    var launch = { kind: "launch", label: open === 0 ? strings.t("start.all") : root.plural("start.missing", missing) }
    if (wind) {
      var out = [{ kind: "end", label: strings.t("end.day") }]
      if (missing > 0) out.push({ kind: "launch", label: strings.t("end.rest") })
      return out
    }
    if (missing > 0) return [launch]
    return [{ kind: "allOpen", label: strings.t("start.allOpen") }]
  }

  function runAction(index) {
    var action = root.actions[index]
    if (!action) return
    if (action.kind === "launch") root.launchAll()
    else if (action.kind === "end") root.askEndDay()
  }

  // --- The list: one entry per row, flattened so the keyboard cursor can
  // walk it. Keys are stable across rebuilds ("ws:4", "app:4:0", "addWs").

  function buildRows(cfg, expanded, kind, editWs, editIndex, seed) {
    var out = []
    var editor = { kind: kind === "app" ? "appEditor" : "workspaceEditor", key: "editor" }
    var newApp = kind === "app" && editIndex < 0
    var newAppPlaced = false
    if (newApp && !Model.findWorkspace(cfg, seed.workspaceId)) {
      out.push(editor)
      newAppPlaced = true
    }
    for (var i = 0; i < cfg.workspaces.length; i++) {
      var ws = cfg.workspaces[i]
      var open = ws.id === expanded
      if (kind === "workspace" && editWs === ws.id) {
        out.push(editor)
      } else {
        out.push({
          kind: "ws", key: "ws:" + ws.id, workspaceId: ws.id, label: root.workspaceTitle(ws),
          summary: Model.appNames(ws), count: ws.apps.length, expanded: open, monitor: ws.monitor || "",
          upId: i > 0 ? cfg.workspaces[i - 1].id : 0,
          downId: i < cfg.workspaces.length - 1 ? cfg.workspaces[i + 1].id : 0
        })
      }
      if (!open) continue
      for (var j = 0; j < ws.apps.length; j++) {
        var app = ws.apps[j]
        if (kind === "app" && editIndex === j && editWs === ws.id) {
          out.push(editor)
          continue
        }
        out.push({
          kind: "app", key: "app:" + ws.id + ":" + j, workspaceId: ws.id, index: j,
          name: app.name, cmd: app.cmd, cls: app["class"] || "",
          first: j === 0, last: j === ws.apps.length - 1
        })
      }
      if (newApp && !newAppPlaced && seed.workspaceId === ws.id) {
        out.push(editor)
        newAppPlaced = true
      } else {
        out.push({ kind: "addApp", key: "addApp:" + ws.id, workspaceId: ws.id, label: root.workspaceTitle(ws) })
      }
    }
    if (newApp && !newAppPlaced) out.push(editor)
    if (kind === "workspace" && editWs === 0) out.push(editor)
    else if (cfg.workspaces.length > 0) out.push({ kind: "addWs", key: "addWs" })
    return out
  }

  onRowsChanged: Qt.callLater(root.rememberRows)

  function rememberRows() {
    var map = ({})
    for (var i = 0; i < root.rows.length; i++) map[root.rows[i].key] = true
    root.knownKeys = map
    root.rowsKnown = true
  }

  function isEntering(key) {
    return root.rowsKnown && key !== "editor" && !root.knownKeys[key]
  }

  function buildCursorKeys(list, actionList, empty, isEditing, broken) {
    if (broken) return []
    var keys = ["toggle"]
    if (empty && !isEditing) keys.push("firstApp", "example")
    for (var a = 0; a < actionList.length; a++) if (actionList[a].kind !== "allOpen") keys.push("action:" + a)
    for (var i = 0; i < list.length; i++) if (list[i].key !== "editor") keys.push(list[i].key)
    return keys
  }

  function rowFor(key) {
    for (var i = 0; i < root.rows.length; i++) if (root.rows[i].key === key) return root.rows[i]
    return null
  }

  function defaultCursor() {
    if (root.isEmpty) return "firstApp"
    for (var i = 0; i < root.cursorKeys.length; i++) if (root.cursorKeys[i] !== "toggle") return root.cursorKeys[i]
    return "toggle"
  }

  // --- Cursor.

  function ensureCursor() {
    if (root.cursorKeys.length === 0 || root.cursorKeys.indexOf(root.cursorKey) !== -1) return
    var parts = root.cursorKey.split(":")
    if (parts[0] !== "action" && parts.length > 1 && root.cursorKeys.indexOf("ws:" + parts[1]) !== -1) root.cursorKey = "ws:" + parts[1]
    else root.cursorKey = root.defaultCursor()
  }

  onCursorKeysChanged: ensureCursor()
  onCursorKeyChanged: scrollCursorIntoView()

  function setCursor(key) {
    if (root.editing || root.pendingRemoval !== null) return
    if (root.cursorKeys.indexOf(key) !== -1) root.cursorKey = key
  }

  function moveCursor(dx, dy) {
    var keys = root.cursorKeys
    if (keys.length === 0) return
    pointerGate.reset()
    if (dy !== 0) {
      var i = keys.indexOf(root.cursorKey)
      i = i < 0 ? 0 : Math.max(0, Math.min(keys.length - 1, i + dy))
      root.cursorKey = keys[i]
      return
    }
    var row = root.rowFor(root.cursorKey)
    if (!row) return
    if (row.kind === "ws") {
      if (dx > 0 && !row.expanded) root.expandedId = row.workspaceId
      else if (dx < 0 && row.expanded) root.expandedId = 0
    } else if ((row.kind === "app" || row.kind === "addApp") && dx < 0) {
      root.expandedId = 0
      root.cursorKey = "ws:" + row.workspaceId
    }
  }

  function scrollCursorIntoView() { root.scrollKeyIntoView(root.cursorKey) }

  function scrollKeyIntoView(key) {
    var flick = root.listFlick
    var column = root.listColumn
    if (!flick || !column) return
    Qt.callLater(function() {
      var item = null
      for (var i = 0; i < column.children.length; i++) {
        if (column.children[i].rowKey === key) { item = column.children[i]; break }
      }
      if (!item) return
      var margin = Style.space(6)
      var top = item.y
      var bottom = top + item.height
      var maxY = Math.max(0, flick.contentHeight - flick.height)
      if (top < flick.contentY + margin) flick.contentY = Math.max(0, top - margin)
      else if (bottom > flick.contentY + flick.height - margin) flick.contentY = Math.min(maxY, bottom + margin - flick.height)
    })
  }

  function focusKeys() {
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  // --- Actions.

  function activateKey(key) {
    root.setCursor(key)
    if (key === "toggle") root.togglePrompt()
    else if (key.indexOf("action:") === 0) root.runAction(parseInt(key.slice(7), 10))
    else if (key === "firstApp") root.openAppEditor(0, -1)
    else if (key === "example") root.useExample()
    else if (key === "addWs") root.openWorkspaceEditor(0)
    else {
      var row = root.rowFor(key)
      if (!row) return
      if (row.kind === "ws") root.toggleExpanded(row.workspaceId)
      else if (row.kind === "app") root.launchApp(row.workspaceId, row.index)
      else if (row.kind === "addApp") root.openAppEditor(row.workspaceId, -1)
    }
  }

  function handleTextKey(text) {
    var key = text.toLowerCase()
    var row = root.rowFor(root.cursorKey)
    if (key === "n") root.openWorkspaceEditor(0)
    else if (key === "a") root.openAppEditor(row ? row.workspaceId : 0, -1)
    else if (key === "o" && row) root.launchWorkspace(row.workspaceId)
    else if (key === "q") root.askEndDay()
    else if (key === "e" && row && row.kind === "ws") root.openWorkspaceEditor(row.workspaceId)
    else if (key === "e" && row && row.kind === "app") root.openAppEditor(row.workspaceId, row.index)
  }

  function removeAtCursor() {
    var row = root.rowFor(root.cursorKey)
    if (!row) return
    if (row.kind === "ws") root.askRemoveWorkspace(row.workspaceId)
    else if (row.kind === "app") root.askRemoveApp(row.workspaceId, row.index)
  }

  function reorderAtCursor(dy) {
    var row = root.rowFor(root.cursorKey)
    if (row && row.kind === "ws") root.moveWorkspace(row.workspaceId, dy)
    else if (row && row.kind === "app") root.moveApp(row.workspaceId, row.index, dy)
  }

  function moveApp(workspaceId, index, dy) {
    if (root.editing) return
    var moved = Model.moveApp(root.config, workspaceId, index, dy)
    if (moved.index === index) return
    if (store.save(moved.config)) root.cursorKey = "app:" + workspaceId + ":" + moved.index
  }

  // Swaps the workspace's number with its neighbour's; what was expanded and
  // the cursor follow the workspace to its new number.
  function moveWorkspace(workspaceId, dy) {
    if (root.editing) return
    var moved = Model.moveWorkspace(root.config, workspaceId, dy)
    if (moved.workspaceId === workspaceId) return
    var expanded = root.expandedId
    if (!store.save(moved.config)) return
    if (expanded === workspaceId) root.expandedId = moved.workspaceId
    else if (expanded === moved.workspaceId) root.expandedId = workspaceId
    root.cursorKey = "ws:" + moved.workspaceId
  }

  // Not while a form is open: rebuilding the list would drop what was typed.
  function toggleExpanded(workspaceId) {
    if (root.editing) return
    root.expandedId = root.expandedId === workspaceId ? 0 : workspaceId
  }

  // Writes "atLogin" into this widget's shell.json entry, keeping its other
  // options; without the shell's API, falls back to the config file.
  function togglePrompt() {
    var on = !root.loginOn
    var api = root.bar ? root.bar.shell : null
    if (api && typeof api.updateEntryInline === "function") {
      var next = ({})
      for (var key in root.settings) next[key] = root.settings[key]
      next.atLogin = on ? "ask" : "off"
      if (api.updateEntryInline(root.pluginId, next)) return
    }
    store.save(Model.setPromptOnLogin(root.config, on))
  }

  function useExample() {
    var example = Model.exampleConfig()
    example.promptOnLogin = root.config.promptOnLogin
    if (store.save(example)) root.cursorKey = "action:0"
  }

  // Everything and a workspace open only what isn't open yet; one app opens
  // even if it is, for a second window.
  function launchScope(scope, force) {
    if (Model.launchPlan(root.config, scope).length === 0) return
    if (root.service) root.service.launchScope(scope, force)
    else localLauncher.launchScope(root.config, root.settings, scope, force)
    root.close()
  }

  function launchAll() { root.launchScope(null, false) }
  function launchWorkspace(workspaceId) { root.launchScope({ workspaceId: workspaceId }, false) }
  function launchApp(workspaceId, index) { root.launchScope({ workspaceId: workspaceId, appIndex: index }, true) }

  function askEndDay() {
    var windows = localLauncher.openWindows(root.config)
    if (windows.length === 0) return
    var names = []
    for (var i = 0; i < windows.length; i++) if (names.indexOf(windows[i].name) === -1) names.push(windows[i].name)
    root.pendingRemoval = {
      kind: "endDay",
      confirm: strings.t("end.confirm"),
      message: Model.fill(strings.tn("end.message", windows.length), root.num(windows.length), names.join(", "))
    }
  }

  // --- Editors.

  function errorText(code, number) {
    if (code === "command") return strings.t("error.command")
    if (code === "taken") return Model.fill(strings.t("error.taken"), root.num(number))
    if (code === "limit") return strings.t("error.limit")
    return strings.t("error.workspace")
  }

  // A NumberField's value, including digits typed but not yet committed.
  function numberFrom(field) {
    var spin = field.field
    var typed = spin && spin.contentItem ? parseInt(String(spin.contentItem.text), 10) : NaN
    return isFinite(typed) ? typed : spin.value
  }

  // Monitors to offer a workspace: any, each connected one, and the one it
  // names if that one is not connected now.
  function monitorOptions(current) {
    var options = [{ value: "", label: strings.t("monitor.any") }]
    var screens = Quickshell.screens
    var seen = false
    for (var i = 0; i < screens.length; i++) {
      options.push({ value: screens[i].name, label: screens[i].name })
      if (screens[i].name === current) seen = true
    }
    if (current && !seen) options.push({ value: current, label: current })
    return options
  }

  function openAppEditor(workspaceId, index) {
    if (root.loadError) return
    var ws = workspaceId ? Model.findWorkspace(root.config, workspaceId) : null
    var app = ws && index >= 0 && index < ws.apps.length ? ws.apps[index] : null
    var target = ws ? ws.id : (Model.nextFreeWorkspaceId(root.config) || 1)
    root.editorSeed = {
      title: app ? Model.fill(strings.t("editor.editApp"), app.name)
        : ws ? Model.fill(strings.t("editor.newApp"), root.workspaceTitle(ws))
        : strings.t("editor.newAppAnywhere"),
      workspaceId: target,
      name: app ? app.name : "",
      cmd: app ? app.cmd : "",
      cls: app ? (app["class"] || "") : ""
    }
    root.editorError = ""
    root.editorWorkspaceId = app ? ws.id : 0
    root.editorIndex = app ? index : -1
    if (ws) root.expandedId = ws.id
    root.editorKind = "app"
    root.scrollKeyIntoView("editor")
  }

  function openWorkspaceEditor(workspaceId) {
    if (root.loadError) return
    var ws = workspaceId ? Model.findWorkspace(root.config, workspaceId) : null
    root.editorSeed = {
      title: ws ? Model.fill(strings.t("editor.editWorkspace"), root.num(ws.id)) : strings.t("editor.newWorkspace"),
      workspaceId: ws ? ws.id : (Model.nextFreeWorkspaceId(root.config) || 1),
      label: ws ? ws.label : "",
      monitor: ws ? (ws.monitor || "") : ""
    }
    root.editorError = ""
    root.editorWorkspaceId = ws ? ws.id : 0
    root.editorIndex = -1
    root.editorKind = "workspace"
    root.scrollKeyIntoView("editor")
  }

  function closeEditor() {
    root.editorKind = ""
    root.editorError = ""
    root.editorIndex = -1
    root.editorWorkspaceId = 0
    root.focusKeys()
  }

  // Return in a field can reach both the field and the form; only the first
  // save counts, or the second would add the app again.
  function saveAppEditor(name, cmd, workspaceNumber, cls) {
    if (root.editorKind !== "app") return
    var result = Model.saveApp(root.config, root.editorWorkspaceId, root.editorIndex, workspaceNumber,
      { name: name, cmd: cmd, "class": cls })
    if (result.error !== "") {
      root.editorError = root.errorText(result.error, workspaceNumber)
      return
    }
    root.closeEditor()
    if (!store.save(result.config)) return
    root.expandedId = result.workspaceId
    root.cursorKey = "app:" + result.workspaceId + ":" + result.index
  }

  function saveWorkspaceEditor(number, label, monitor) {
    if (root.editorKind !== "workspace") return
    var original = root.editorWorkspaceId
    var result = Model.saveWorkspace(root.config, original, number, label, monitor)
    if (result.error !== "") {
      root.editorError = root.errorText(result.error, number)
      return
    }
    var keepOpen = original !== 0 && root.expandedId === original
    root.closeEditor()
    if (!store.save(result.config)) return
    if (keepOpen) root.expandedId = number
    root.cursorKey = "ws:" + number
  }

  // --- Removal and ending the day, always confirmed.

  function askRemoveWorkspace(workspaceId) {
    var ws = Model.findWorkspace(root.config, workspaceId)
    if (!ws) return
    root.cursorKey = "ws:" + ws.id
    var count = ws.apps.length
    root.pendingRemoval = {
      kind: "workspace", workspaceId: ws.id,
      message: count > 0
        ? Model.fill(strings.tn("confirm.removeWorkspace", count), root.num(ws.id), root.workspaceTitle(ws), root.num(count))
        : Model.fill(strings.t("confirm.removeEmptyWorkspace"), root.num(ws.id), root.workspaceTitle(ws))
    }
  }

  function askRemoveApp(workspaceId, index) {
    var ws = Model.findWorkspace(root.config, workspaceId)
    if (!ws || index < 0 || index >= ws.apps.length) return
    root.cursorKey = "app:" + ws.id + ":" + index
    root.pendingRemoval = {
      kind: "app", workspaceId: ws.id, index: index,
      message: Model.fill(strings.t("confirm.removeApp"), ws.apps[index].name, root.num(ws.id) + " · " + root.workspaceTitle(ws))
    }
  }

  function confirmRemoval() {
    var pending = root.pendingRemoval
    root.pendingRemoval = null
    if (!pending) return
    if (pending.kind === "endDay") {
      if (root.service) root.service.endDay()
      else localLauncher.endDay(root.config)
      root.close()
    } else if (pending.kind === "workspace") {
      if (store.save(Model.removeWorkspace(root.config, pending.workspaceId)) && root.expandedId === pending.workspaceId) root.expandedId = 0
    } else {
      store.save(Model.removeApp(root.config, pending.workspaceId, pending.index))
    }
  }

  onOpenedChanged: if (opened) {
    root.hourNow = new Date().getHours()
    if (root.editing) {
      root.editorKind = ""
      root.editorError = ""
    }
    root.pendingRemoval = null
    pointerGate.reset()
    root.cursorKey = root.defaultCursor()
    if (root.listFlick) root.listFlick.contentY = 0
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.runner.justFinished ? "\u{F012C}" : (root.appCount > 0 ? "\u{F140B}" : "\u{F140C}")
    labelText: root.runner.running ? root.num(root.runner.done) + "/" + root.num(root.runner.total)
      : (root.setting("showCount", false) === true && root.appCount > 0 ? root.num(root.openCount) + "/" + root.num(root.appCount) : "")
    tooltipText: root.opened ? ""
      : root.appCount > 0 ? root.fill(root.t("bar.tooltipStatus"), root.num(root.openCount), root.num(root.appCount))
      : root.t("bar.tooltip")
    onPressed: root.toggle()

    // Pulses while a routine is starting.
    SequentialAnimation on opacity {
      running: root.runner.running && Style.duration(600) > 0
      loops: Animation.Infinite
      NumberAnimation { to: 0.4; duration: Style.duration(600); easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: Style.duration(600); easing.type: Easing.InOutSine }
      onRunningChanged: if (!running) button.opacity = 1
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(640))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias listFlick: listFlick
      property alias listColumn: listColumn
      // Components the panel kit instantiates (the hero's icon and trailing
      // control) reach the widget through this.
      readonly property var host: root

      implicitHeight: column.implicitHeight
      anchors.fill: parent
      blocked: root.editing || root.pendingRemoval !== null
      reorderable: true

      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: function(modifiers) { root.activateKey(root.cursorKey) }
      onCloseRequested: root.close()
      onDeleteRequested: root.removeAtCursor()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onReorderRequested: function(dy) { root.reorderAtCursor(dy) }
      onTextKey: function(text, modifiers) { root.handleTextKey(text) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(14)

        PanelHero {
          id: hero
          width: parent.width
          title: root.heroTitle
          meta: root.heroMeta
          foreground: root.foreground
          fontFamily: root.fontFamily

          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: keyCatcher.host.appCount > 0 ? "\u{F140B}" : "\u{F140C}"
              color: keyCatcher.host.appCount > 0 ? keyCatcher.host.foreground : keyCatcher.host.dim
              font.family: keyCatcher.host.fontFamily
              font.pixelSize: Style.font.display
            }
          }

          trailingControl: Component {
            Row {
              visible: !keyCatcher.host.loadError
              spacing: Style.space(8)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: keyCatcher.host.t("hero.atLogin")
                color: keyCatcher.host.dim
                font.family: keyCatcher.host.fontFamily
                font.pixelSize: Style.font.caption
              }

              ToggleSwitch {
                id: promptSwitch
                anchors.verticalCenter: parent.verticalCenter
                checked: keyCatcher.host.loginOn
                hasCursor: keyCatcher.host.cursorVisible && keyCatcher.host.cursorKey === "toggle"
                foreground: keyCatcher.host.foreground
                onHovered: function(on) { if (on) keyCatcher.host.setCursor("toggle") }
                onToggled: keyCatcher.host.togglePrompt()

                PanelToolTip {
                  visible: promptSwitch.containsMouse
                  text: keyCatcher.host.t("hero.atLoginTip")
                  fontFamily: keyCatcher.host.fontFamily
                }
              }
            }
          }
        }

        Text {
          visible: root.loadError
          width: parent.width
          textFormat: Text.PlainText
          text: root.fill(root.t("error.loadFile"), store.path)
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WrapAnywhere
        }

        Row {
          id: actionRow
          visible: root.actions.length > 0
          width: parent.width
          spacing: Style.space(8)

          Repeater {
            model: root.actions

            delegate: Button {
              required property var modelData
              required property int index
              width: root.actions.length > 1
                ? (index === 0 ? (actionRow.width - actionRow.spacing) * 0.62 : (actionRow.width - actionRow.spacing) * 0.38)
                : actionRow.width
              text: modelData.label
              iconText: modelData.kind === "launch" ? "\u{F040A}" : ""
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              enabled: modelData.kind !== "allOpen"
              hasCursor: root.cursorVisible && root.cursorKey === "action:" + index
              onHovered: function(isHovered) { if (isHovered) root.setCursor("action:" + index) }
              onClicked: root.runAction(index)
            }
          }
        }

        Column {
          visible: root.isEmpty && !root.editing && !root.loadError
          width: parent.width
          spacing: Style.space(10)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.t("empty.title")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.t("empty.body")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
          }

          Button {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.t("empty.addFirst")
            iconText: "\u{F0415}"
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            hasCursor: root.cursorVisible && root.cursorKey === "firstApp"
            onHovered: function(isHovered) { if (isHovered) root.setCursor("firstApp") }
            onClicked: root.activateKey("firstApp")
          }

          Button {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.t("empty.example")
            foreground: root.foreground
            fontFamily: root.fontFamily
            hasCursor: root.cursorVisible && root.cursorKey === "example"
            onHovered: function(isHovered) { if (isHovered) root.setCursor("example") }
            onClicked: root.activateKey("example")
          }
        }

        PanelSeparator {
          visible: root.rows.length > 0
          foreground: root.foreground
        }

        PanelSectionHeader {
          visible: !root.isEmpty
          text: root.t("section.workspaces")
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Flickable {
          id: listFlick
          visible: root.rows.length > 0
          width: parent.width
          height: Math.min(listColumn.implicitHeight, Style.space(420))
          contentWidth: width
          contentHeight: listColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          Column {
            id: listColumn
            width: listFlick.width
            spacing: Style.space(2)

            Repeater {
              model: root.rows

              delegate: Item {
                id: rowSlot
                required property var modelData
                readonly property string rowKey: modelData.key

                width: listColumn.width
                height: rowLoader.item ? rowLoader.item.implicitHeight : 0
                transform: Translate { id: rowShift }

                // Rows that just appeared ease in; with animations off they
                // are simply there.
                Component.onCompleted: if (root.isEntering(rowKey) && Style.duration(140) > 0) enterAnimation.start()

                ParallelAnimation {
                  id: enterAnimation
                  NumberAnimation { target: rowSlot; property: "opacity"; from: 0; to: 1; duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
                  NumberAnimation { target: rowShift; property: "y"; from: -Style.space(4); to: 0; duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
                }

                Loader {
                  id: rowLoader
                  width: parent.width
                  sourceComponent: {
                    var kind = rowSlot.modelData.kind
                    if (kind === "ws") return workspaceRow
                    if (kind === "app") return appRow
                    if (kind === "addApp" || kind === "addWs") return actionRowItem
                    if (kind === "appEditor") return appEditor
                    if (kind === "workspaceEditor") return workspaceEditor
                    return null
                  }
                }

                Component { id: workspaceRow; WorkspaceRow { host: root; entry: rowSlot.modelData } }
                Component { id: appRow; AppRow { host: root; entry: rowSlot.modelData } }
                Component { id: actionRowItem; ActionRow { host: root; entry: rowSlot.modelData } }
                Component { id: appEditor; AppEditor { host: root } }
                Component { id: workspaceEditor; WorkspaceEditor { host: root } }
              }
            }
          }
        }
      }

      ConfirmDialog {
        id: removeConfirm
        anchors.fill: parent
        z: 20
        opened: root.pendingRemoval !== null
        message: root.pendingRemoval ? root.pendingRemoval.message : ""
        confirmText: root.pendingRemoval && root.pendingRemoval.confirm ? root.pendingRemoval.confirm : root.t("confirm.remove")
        cancelText: root.t("confirm.cancel")
        foreground: root.foreground
        fontFamily: root.fontFamily
        onOpenedChanged: {
          // The destructive choice is preselected, so x then Return removes, as elsewhere.
          selectedIndex = 1
          if (opened) forceActiveFocus()
          else root.focusKeys()
        }
        Keys.onPressed: function(event) {
          handleKey(event)
          event.accepted = true
        }
        onCanceled: root.pendingRemoval = null
        onConfirmed: root.confirmRemoval()
      }
    }
  }
}
