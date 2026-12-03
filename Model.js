// Pure data model for Omastart: parsing and validating the saved config,
// the edits the panel makes to it, and turning it into launch commands.
// No QML here, so tests/model.test.js can run it under node.

var LIMITS = {
  workspaces: 50,
  appsPerWorkspace: 30,
  label: 40,
  name: 60,
  cmd: 1000,
  cls: 120,
  minId: 1,
  maxId: 99,
  // An app's minimum width beside another window, in pixels.
  minWidth: 200,
  maxWidth: 8000
}

var SCHEMA_VERSION = 2

function emptyConfig() {
  return { version: SCHEMA_VERSION, promptOnLogin: true, workspaces: [] }
}

// What "Start from the example" fills an empty config with.
function exampleConfig() {
  return normalize({
    workspaces: [
      { id: 1, label: "Browser", apps: [{ name: "Chromium", cmd: "chromium" }] },
      { id: 2, label: "Terminal", apps: [{ name: "Terminal", cmd: "xdg-terminal-exec" }] },
      { id: 3, label: "Editor", apps: [{ name: "VS Code", cmd: "code" }] },
      { id: 4, label: "Comms", apps: [{ name: "WhatsApp", cmd: "omarchy-launch-webapp https://web.whatsapp.com/" }] }
    ]
  })
}

// Strings from the config file are untrusted: control characters (newlines
// included) become spaces, and length is capped.
function cleanString(value, max) {
  var s = typeof value === "string" ? value : (typeof value === "number" && isFinite(value) ? String(value) : "")
  s = s.replace(/[\u0000-\u001f\u007f]/g, " ").trim()
  if (s.length > max) s = s.slice(0, max).trim()
  return s
}

// A monitor (output) name such as "DP-3" or "eDP-1", or "".
function monitorName(value) {
  var name = cleanString(value, 40)
  return /^[A-Za-z0-9._-]+$/.test(name) ? name : ""
}

// A Hyprland workspace number we accept, or 0.
function workspaceId(value) {
  var n = NaN
  if (typeof value === "number") n = value
  else if (typeof value === "string" && /^\s*\d+\s*$/.test(value)) n = parseInt(value, 10)
  if (!isFinite(n) || Math.floor(n) !== n || n < LIMITS.minId || n > LIMITS.maxId) return 0
  return n
}

function normalizeApp(raw) {
  if (!raw || typeof raw !== "object") return null
  var cmd = cleanString(raw.cmd, LIMITS.cmd)
  if (cmd === "") return null
  var name = cleanString(raw.name, LIMITS.name)
  if (name === "") name = cleanString(cmd.split(" ")[0], LIMITS.name)
  var app = { name: name, cmd: cmd }
  var cls = cleanString(raw["class"], LIMITS.cls)
  if (cls !== "") app["class"] = cls
  var minWidth = appMinWidth(raw.minWidth)
  if (minWidth) app.minWidth = minWidth
  return app
}

// An app's minimum width in pixels, or 0 for none or a value out of range.
function appMinWidth(value) {
  var n = typeof value === "number" ? value : (typeof value === "string" && /^\s*\d+\s*$/.test(value) ? parseInt(value, 10) : NaN)
  if (!isFinite(n)) return 0
  n = Math.round(n)
  return n >= LIMITS.minWidth && n <= LIMITS.maxWidth ? n : 0
}

// Any parsed JSON value -> a valid config. Workspaces are sorted by number,
// duplicates are merged into the first, and invalid entries are dropped.
function normalize(raw) {
  var out = emptyConfig()
  if (!raw || typeof raw !== "object") return out
  if (raw.promptOnLogin === false) out.promptOnLogin = false

  var list = Array.isArray(raw.workspaces) ? raw.workspaces : []
  var byId = {}
  for (var i = 0; i < list.length; i++) {
    var w = list[i]
    if (!w || typeof w !== "object") continue
    var id = workspaceId(w.id)
    if (!id) continue
    var ws = byId[id]
    if (!ws) {
      if (out.workspaces.length >= LIMITS.workspaces) continue
      ws = { id: id, label: cleanString(w.label, LIMITS.label), apps: [] }
      var monitor = monitorName(w.monitor)
      if (monitor !== "") ws.monitor = monitor
      byId[id] = ws
      out.workspaces.push(ws)
    }
    var apps = Array.isArray(w.apps) ? w.apps : []
    for (var j = 0; j < apps.length && ws.apps.length < LIMITS.appsPerWorkspace; j++) {
      var app = normalizeApp(apps[j])
      if (app) ws.apps.push(app)
    }
  }
  out.workspaces.sort(function(a, b) { return a.id - b.id })
  return out
}

// File text -> config, or null when the file is not valid JSON (the caller
// must then leave the file alone rather than overwrite what the user wrote).
function parseConfig(text) {
  var trimmed = String(text || "").trim()
  if (trimmed === "") return emptyConfig()
  try {
    return normalize(JSON.parse(trimmed))
  } catch (e) {
    return null
  }
}

function serializeConfig(config) {
  return JSON.stringify(normalize(config), null, 2) + "\n"
}

function cloneConfig(config) {
  return normalize(JSON.parse(JSON.stringify(config)))
}

function findWorkspace(config, id) {
  for (var i = 0; i < config.workspaces.length; i++) {
    if (config.workspaces[i].id === id) return config.workspaces[i]
  }
  return null
}

function hasAnyApps(config) {
  return appCount(config) > 0
}

function appCount(config) {
  var n = 0
  for (var i = 0; i < config.workspaces.length; i++) n += config.workspaces[i].apps.length
  return n
}

function workspacesWithApps(config) {
  var n = 0
  for (var i = 0; i < config.workspaces.length; i++) if (config.workspaces[i].apps.length > 0) n++
  return n
}

// Smallest workspace number not in use, for a new workspace's default.
function nextFreeWorkspaceId(config) {
  for (var id = LIMITS.minId; id <= LIMITS.maxId; id++) {
    if (!findWorkspace(config, id)) return id
  }
  return 0
}

function appNames(ws) {
  var names = []
  for (var i = 0; i < ws.apps.length; i++) names.push(ws.apps[i].name)
  return names.join(", ")
}

function setPromptOnLogin(config, on) {
  var next = cloneConfig(config)
  next.promptOnLogin = !!on
  return next
}

// New workspace (originalId 0) or an edit of one. Returns { config, error }:
// error is "" or "workspace" (bad number), "taken" (number in use), "limit".
function saveWorkspace(config, originalId, id, label, monitor) {
  var target = workspaceId(id)
  if (!target) return { config: config, error: "workspace" }
  var next = cloneConfig(config)
  var clash = findWorkspace(next, target)
  if (clash && target !== originalId) return { config: config, error: "taken" }
  var cleanLabel = cleanString(label, LIMITS.label)
  var cleanMonitor = monitorName(monitor)
  var ws
  if (!originalId) {
    if (next.workspaces.length >= LIMITS.workspaces) return { config: config, error: "limit" }
    ws = { id: target, label: cleanLabel, apps: [] }
    next.workspaces.push(ws)
  } else {
    ws = findWorkspace(next, originalId)
    if (!ws) return { config: config, error: "workspace" }
    ws.id = target
    ws.label = cleanLabel
  }
  if (monitor !== undefined) {
    if (cleanMonitor !== "") ws.monitor = cleanMonitor
    else delete ws.monitor
  }
  return { config: normalize(next), error: "" }
}

function removeWorkspace(config, id) {
  var next = cloneConfig(config)
  next.workspaces = next.workspaces.filter(function(w) { return w.id !== id })
  return next
}

// New app (originalIndex -1) or an edit, possibly moving it to another
// workspace, which is created when missing. Returns { config, error, workspaceId, index }:
// error is "" or "command" (empty command), "workspace" (bad number), "limit".
function saveApp(config, originalWorkspaceId, originalIndex, targetWorkspaceId, fields) {
  var app = normalizeApp(fields)
  if (!app) return { config: config, error: "command", workspaceId: 0, index: -1 }
  var target = workspaceId(targetWorkspaceId)
  if (!target) return { config: config, error: "workspace", workspaceId: 0, index: -1 }

  var next = cloneConfig(config)
  var source = originalIndex >= 0 ? findWorkspace(next, originalWorkspaceId) : null
  var editing = !!source && originalIndex < source.apps.length
  // The editor doesn't show every field (minWidth lives in the file), so an
  // edit keeps what it doesn't set.
  if (editing && fields.minWidth === undefined && source.apps[originalIndex].minWidth) {
    app.minWidth = source.apps[originalIndex].minWidth
  }

  if (editing && target === originalWorkspaceId) {
    source.apps[originalIndex] = app
    return { config: normalize(next), error: "", workspaceId: target, index: originalIndex }
  }

  var dest = findWorkspace(next, target)
  if (!dest) {
    if (next.workspaces.length >= LIMITS.workspaces) return { config: config, error: "limit", workspaceId: 0, index: -1 }
    dest = { id: target, label: "", apps: [] }
    next.workspaces.push(dest)
  }
  if (dest.apps.length >= LIMITS.appsPerWorkspace) return { config: config, error: "limit", workspaceId: 0, index: -1 }
  if (editing) source.apps.splice(originalIndex, 1)
  dest.apps.push(app)
  var index = dest.apps.length - 1
  return { config: normalize(next), error: "", workspaceId: target, index: index }
}

function removeApp(config, workspaceId, index) {
  var next = cloneConfig(config)
  var ws = findWorkspace(next, workspaceId)
  if (ws && index >= 0 && index < ws.apps.length) ws.apps.splice(index, 1)
  return next
}

// Moves a workspace one place up (delta -1) or down (+1) in the list. The
// list follows Hyprland's workspace numbers, so it swaps numbers with its
// neighbour: its apps and name go to the neighbour's number and back.
// Returns { config, workspaceId } with its new number (unchanged at an end).
function moveWorkspace(config, id, delta) {
  var next = cloneConfig(config)
  var list = next.workspaces
  var from = -1
  for (var i = 0; i < list.length; i++) {
    if (list[i].id === id) { from = i; break }
  }
  var to = from + (delta < 0 ? -1 : 1)
  if (from < 0 || to < 0 || to >= list.length) return { config: config, workspaceId: id }
  var other = list[to].id
  list[to].id = id
  list[from].id = other
  return { config: normalize(next), workspaceId: other }
}

// Moves an app up (delta -1) or down (+1) inside its workspace.
// Returns { config, index } with the app's new index.
function moveApp(config, workspaceId, index, delta) {
  var next = cloneConfig(config)
  var ws = findWorkspace(next, workspaceId)
  if (!ws || index < 0 || index >= ws.apps.length) return { config: config, index: index }
  var to = Math.max(0, Math.min(ws.apps.length - 1, index + delta))
  if (to === index) return { config: config, index: index }
  var moved = ws.apps.splice(index, 1)[0]
  ws.apps.splice(to, 0, moved)
  return { config: next, index: to }
}

// Launch jobs, in workspace order. scope narrows it to one workspace
// ({ workspaceId }) or one app ({ workspaceId, appIndex }).
function launchPlan(config, scope) {
  var plan = []
  var onlyWs = scope && scope.workspaceId ? scope.workspaceId : 0
  var onlyApp = scope && typeof scope.appIndex === "number" ? scope.appIndex : -1
  for (var i = 0; i < config.workspaces.length; i++) {
    var ws = config.workspaces[i]
    if (onlyWs && ws.id !== onlyWs) continue
    for (var j = 0; j < ws.apps.length; j++) {
      if (onlyApp >= 0 && j !== onlyApp) continue
      var app = ws.apps[j]
      plan.push({ workspaceId: ws.id, name: app.name, cmd: app.cmd, cls: app["class"] || "" })
    }
  }
  return plan
}

function planNeedsClients(plan) {
  for (var i = 0; i < plan.length; i++) if (plan[i].cls) return true
  return false
}

// The open windows' app ids (window classes) as a lookup set, lowercased.
function classSet(appIds) {
  var set = {}
  var list = Array.isArray(appIds) ? appIds : []
  for (var i = 0; i < list.length; i++) {
    if (typeof list[i] === "string" && list[i] !== "") set[list[i].toLowerCase()] = true
  }
  return set
}

function isOpen(cls, openSet) {
  return !!cls && !!openSet && openSet[String(cls).toLowerCase()] === true
}

// Splits a plan into jobs to run and jobs skipped because a window of the
// job's class is already open. appIds are the open windows' classes.
function filterRunning(plan, appIds) {
  var open = classSet(appIds)
  var launch = []
  var skipped = []
  for (var j = 0; j < plan.length; j++) {
    var job = plan[j]
    if (job.cls && open[job.cls.toLowerCase()]) skipped.push(job)
    else launch.push(job)
  }
  return { launch: launch, skipped: skipped }
}

// The words of a command line (commands here are plain; quotes are not parsed).
function commandWords(cmd) {
  return cleanString(cmd, LIMITS.cmd).split(/\s+/).filter(function(w) { return w !== "" })
}

// The window class a Chromium web app gets for a URL, as Omarchy's
// omarchy-launch-webapp opens it: chrome-<host>__<path>-Default.
function webAppClass(url) {
  var m = /^https?:\/\/([^\/?#\s]+)([^?#\s]*)/i.exec(String(url || ""))
  if (!m) return ""
  var path = m[2].replace(/^\/+|\/+$/g, "").replace(/\//g, "_")
  return "chrome-" + m[1].toLowerCase() + "__" + path + "-Default"
}

// A best guess at the window class (Wayland app id) a command opens, for
// apps saved without one: the program's name, past `env VAR=…`, or a web
// app's Chromium class. An app's own class or its desktop entry's wins.
function guessClass(cmd) {
  var words = commandWords(cmd)
  var i = words[0] === "env" ? 1 : 0
  while (i < words.length && /^[A-Za-z_][A-Za-z0-9_]*=/.test(words[i])) i++
  var program = words[i] || ""
  if (program === "omarchy-launch-webapp") return webAppClass(words[i + 1])
  return program.split("/").pop()
}

// A desktop entry's Exec line without its field codes (%U, %f, …) or the
// file-forwarding markers Flatpak wraps them in (@@u … @@): no files are
// passed when Omastart opens an app.
function stripFieldCodes(exec) {
  return String(exec || "")
    .replace(/(^|\s)%[a-zA-Z](?=\s|$)/g, "")
    .replace(/(^|\s)@@u?(?=\s|$)/g, "")
    .replace(/\s+/g, " ")
    .trim()
}

// Installed apps matching a query, best first: name starts with it, then
// name contains it, then other words about the app do.
function searchApps(entries, query, limit) {
  var list = Array.isArray(entries) ? entries : []
  var q = String(query || "").trim().toLowerCase()
  var max = limit > 0 ? limit : 6
  if (q === "") return list.slice(0, max)
  var scored = []
  for (var i = 0; i < list.length; i++) {
    var e = list[i] || {}
    var name = String(e.name || "").toLowerCase()
    var more = (String(e.generic || "") + " " + String(e.keywords || "") + " " + String(e.cmd || "")).toLowerCase()
    var score = name.indexOf(q) === 0 ? 0 : name.indexOf(q) > 0 ? 1 : more.indexOf(q) >= 0 ? 2 : -1
    if (score >= 0) scored.push({ score: score, index: i, entry: e })
  }
  scored.sort(function(a, b) { return a.score - b.score || a.index - b.index })
  return scored.slice(0, max).map(function(s) { return s.entry })
}

// Part of the day for a greeting, in the bands Omarchy's Elsewhen uses.
function dayPart(hour) {
  var h = Math.floor(Number(hour))
  if (!(h >= 0 && h < 24)) return "morning"
  if (h < 5) return "night"
  if (h < 12) return "morning"
  if (h < 18) return "afternoon"
  return "evening"
}

// How much of the routine is open: "empty" (nothing configured), "none",
// "some" or "all".
function openState(open, total) {
  if (!(total > 0)) return "empty"
  if (!(open > 0)) return "none"
  return open >= total ? "all" : "some"
}

var DAY_NAMES = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

function clockMinutes(text) {
  var m = /^(\d{1,2}):(\d{2})$/.exec(String(text || "").trim())
  if (!m) return -1
  var h = parseInt(m[1], 10)
  var min = parseInt(m[2], 10)
  return h < 24 && min < 60 ? h * 60 + min : -1
}

// What to do after login: "ask", "start" or "off". settings is the widget's
// entry in shell.json (atLogin, days, askUntil); promptOnLogin is the 1.1
// switch, used when atLogin is not set.
function loginMode(settings, promptOnLogin, date) {
  var s = settings && typeof settings === "object" ? settings : {}
  var mode = typeof s.atLogin === "string" ? s.atLogin : (promptOnLogin === false ? "off" : "ask")
  if (mode !== "ask" && mode !== "start") return "off"
  var when = date instanceof Date ? date : new Date()
  if (Array.isArray(s.days) && s.days.length > 0) {
    var days = s.days.map(function(d) { return String(d).toLowerCase().slice(0, 3) })
    if (days.indexOf(DAY_NAMES[when.getDay()]) === -1) return "off"
  }
  var until = clockMinutes(s.askUntil)
  if (until >= 0 && when.getHours() * 60 + when.getMinutes() >= until) return "off"
  return mode
}

// Launch pacing from the widget's settings.
function launchOptions(settings) {
  var s = settings && typeof settings === "object" ? settings : {}
  var interval = parseInt(s.intervalMs, 10)
  return {
    oneAtATime: s.oneAtATime !== false,
    intervalMs: isFinite(interval) ? Math.max(0, Math.min(5000, interval)) : 500,
    afterStart: workspaceId(s.afterStart)
  }
}

// Workspace number -> monitor, for workspaces that name one.
function monitorMap(config) {
  var map = {}
  for (var i = 0; i < config.workspaces.length; i++) {
    var ws = config.workspaces[i]
    if (ws.monitor) map[String(ws.id)] = ws.monitor
  }
  return map
}

// Omarchy gives every monitor workspaces 1-10 of its own, which Hyprland
// numbers in a block of ten per monitor: the laptop panel 1-10, the next
// monitor 11-20, and so on (default/hypr/monitor-workspaces.lua). The bar
// shows each monitor's block as 1-10.
var SLOTS = 10

// A workspace id Hyprland can be handed, or 0. Wider than workspaceId: a
// routine's 1-10 land in any monitor's block.
function hyprlandId(value) {
  var n = NaN
  if (typeof value === "number") n = value
  else if (typeof value === "string" && /^\s*\d+\s*$/.test(value)) n = parseInt(value, 10)
  if (!isFinite(n) || Math.floor(n) !== n || n < 1 || n > 100000) return 0
  return n
}

// Connector -> block, from the file Hyprland keeps them in
// (~/.local/state/omarchy/monitors/workspaces): one line per monitor ever
// seen, "block<TAB>connector<TAB>identity", the connector empty while unplugged.
function parseMonitorBlocks(text) {
  var blocks = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var fields = lines[i].split("\t")
    if (fields.length < 3 || fields[1] === "" || !/^\d+$/.test(fields[0])) continue
    blocks[fields[1]] = parseInt(fields[0], 10)
  }
  return blocks
}

function blockOfId(id) {
  var n = hyprlandId(id)
  return n ? Math.floor((n - 1) / SLOTS) : 0
}

// The Hyprland workspace a routine's workspace number opens on, given the
// block of the monitor it goes to. 1-10 are the numbers the bar shows, so
// they go in that block; anything higher is taken as Hyprland's own id.
function hyprlandWorkspace(number, block) {
  var id = workspaceId(number)
  if (!id) return 0
  if (id > SLOTS) return id
  var b = typeof block === "number" && isFinite(block) && block >= 0 ? Math.floor(block) : 0
  return b * SLOTS + id
}

// The routine workspace a Hyprland workspace is, in whichever monitor's block
// it sits (44 is the routine's 4 on a monitor whose block is 4), or null.
// A routine number above 10 is Hyprland's own id, so it is matched first.
function routineWorkspaceFor(config, workspace) {
  var n = hyprlandId(workspace)
  if (!n || !config || !Array.isArray(config.workspaces)) return null
  var exact = n > SLOTS ? findWorkspace(config, n) : null
  return exact || findWorkspace(config, (n - 1) % SLOTS + 1)
}

// The plan with each job moved to the Hyprland workspace it opens on, and
// Hyprland workspace -> monitor for the workspaces that name one. blockFor
// gives the block of a monitor by connector, or of the focused monitor for "".
function placePlan(plan, config, blockFor) {
  var placed = []
  var monitors = {}
  for (var i = 0; i < plan.length; i++) {
    var ws = findWorkspace(config, plan[i].workspaceId)
    var monitor = ws && ws.monitor ? ws.monitor : ""
    var id = hyprlandWorkspace(plan[i].workspaceId, blockFor(monitor))
    if (!id) continue
    var job = {}
    for (var k in plan[i]) job[k] = plan[i][k]
    job.routineId = plan[i].workspaceId
    job.workspaceId = id
    placed.push(job)
    if (monitor) monitors[String(id)] = monitor
  }
  return { plan: placed, monitors: monitors }
}

// A window address as Hyprland's dispatchers take it (0x…), or "".
function hexAddress(address) {
  var a = String(address || "").trim()
  if (a !== "" && a.indexOf("0x") !== 0) a = "0x" + a
  return /^0x[0-9a-f]+$/i.test(a) ? a : ""
}

// An `openwindow` event's data, "address,workspace,class,title", or null.
function parseOpenWindow(data) {
  var parts = String(data || "").split(",")
  if (parts.length < 3) return null
  var address = hexAddress(parts[0])
  if (address === "") return null
  return { address: address, workspace: parts[1], cls: parts[2] }
}

function moveWindowArg(address, workspace) {
  var a = hexAddress(address)
  var id = hyprlandId(workspace)
  if (a === "" || !id) return ""
  return 'hl.dsp.window.move({ workspace = "' + id + '", follow = false, window = "address:' + a + '" })'
}

function closeWindowArg(address) {
  var a = hexAddress(address)
  return a === "" ? "" : 'hl.dsp.window.close({ window = "address:' + a + '" })'
}

function moveWorkspaceArg(workspace, monitor) {
  var id = hyprlandId(workspace)
  var name = monitorName(monitor)
  if (!id || name === "") return ""
  return 'hl.dsp.workspace.move({ workspace = "' + id + '", monitor = "' + name + '" })'
}

function focusWorkspaceArg(workspace) {
  var id = hyprlandId(workspace)
  return id ? 'hl.dsp.focus({ workspace = "' + id + '" })' : ""
}

function swapWindowsArg(address, other) {
  var a = hexAddress(address)
  var b = hexAddress(other)
  if (a === "" || b === "" || a === b) return ""
  return 'hl.dsp.window.swap({ window = "address:' + a + '", with = "address:' + b + '" })'
}

function resizeWindowArg(address, width, height) {
  var a = hexAddress(address)
  var w = Math.round(Number(width))
  var h = Math.round(Number(height))
  if (a === "" || !isFinite(w) || !isFinite(h) || w < 1 || h < 1) return ""
  return 'hl.dsp.window.resize({ x = ' + w + ', y = ' + h + ', window = "address:' + a + '" })'
}

// The windows Hyprland tiles on one workspace, from `hyprctl -j clients`, as
// [{ address, cls, x, y, width, height }]: shown, not floating, not fullscreen.
function tiledWindows(clients, workspaceName) {
  var out = []
  var list = Array.isArray(clients) ? clients : []
  for (var i = 0; i < list.length; i++) {
    var c = list[i]
    if (!c || !c.workspace || String(c.workspace.name) !== String(workspaceName)) continue
    if (c.floating || c.hidden || c.mapped === false || c.fullscreen) continue
    var at = Array.isArray(c.at) ? c.at : []
    var size = Array.isArray(c.size) ? c.size : []
    var address = hexAddress(c.address)
    if (address === "" || at.length < 2 || size.length < 2) continue
    out.push({ address: address, cls: String(c["class"] || ""), x: at[0], y: at[1], width: size[0], height: size[1] })
  }
  return out
}

// How to put a tiled workspace's windows in the routine's order and give an
// app its minimum width. Places are read left to right, then top to bottom;
// a swap trades two windows' places, and each place keeps its size, which is
// why the width comes after the order. rankOf(cls) is the app's position in
// the routine, or -1 for a window the routine doesn't have: those keep their
// place, and the routine's apps are sorted among the places they hold.
// minWidthOf(cls) is the app's minWidth, or 0.
// Returns { swaps: [[address, address]], resize: { address, width, height } or null }.
function arrangePlan(windows, rankOf, minWidthOf) {
  var places = (windows || []).slice().sort(function(a, b) { return a.x - b.x || a.y - b.y })
  var plan = { swaps: [], resize: null }
  if (places.length < 2) return plan

  var ranked = places.map(function(w, i) {
    var r = rankOf(w.cls)
    return { w: w, place: i, rank: typeof r === "number" && r >= 0 ? r : -1 }
  })
  var inOrder = ranked.filter(function(e) { return e.rank >= 0 })
    .sort(function(a, b) { return a.rank - b.rank || a.place - b.place })
  var next = 0
  var wanted = ranked.map(function(e) { return e.rank >= 0 ? inOrder[next++].w.address : e.w.address })

  var current = places.map(function(w) { return w.address })
  for (var i = 0; i < current.length; i++) {
    if (current[i] === wanted[i]) continue
    var j = current.indexOf(wanted[i])
    plan.swaps.push([current[i], wanted[i]])
    current[j] = current[i]
    current[i] = wanted[i]
  }

  // Width only for two windows side by side: resizing the right one moves the
  // split the wrong way, so it's done by resizing the left one.
  var left = places[0]
  var right = places[1]
  if (places.length !== 2 || left.y !== right.y || left.height !== right.height) return plan
  var clsOf = {}
  for (var k = 0; k < places.length; k++) clsOf[places[k].address] = places[k].cls
  var total = left.width + right.width
  var leftMin = minWidthOf(clsOf[current[0]]) || 0
  var rightMin = minWidthOf(clsOf[current[1]]) || 0
  // The left window's new width: wider for its own minimum, or narrower to
  // leave the right one its minimum. The other window keeps at least
  // LIMITS.minWidth either way.
  var width = left.width
  if (leftMin > left.width) width = Math.min(leftMin, total - LIMITS.minWidth)
  else if (rightMin > right.width) width = Math.max(total - rightMin, LIMITS.minWidth)
  if (width !== left.width) plan.resize = { address: current[0], width: width, height: left.height }
  return plan
}

// Fills %1..%9 in a translated string. Unlike String.arg it tolerates a
// placeholder a language leaves out (a plural "one" form without the count).
function fill(template) {
  var args = arguments
  return String(template).replace(/%([1-9])/g, function(match, digit) {
    var value = args[Number(digit)]
    return value === undefined ? match : String(value)
  })
}

// Escapes a shell command for a Lua double-quoted string literal passed to
// `hyprctl dispatch`.
function luaQuote(str) {
  return String(str)
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/\n/g, "\\n")
    .replace(/\r/g, "\\r")
}

// The Lua expression that runs cmd on a workspace without switching to it,
// or "" when the workspace number is not valid.
function dispatchArg(cmd, workspace) {
  var id = hyprlandId(workspace)
  if (!id || cleanString(cmd, LIMITS.cmd) === "") return ""
  return 'hl.dsp.exec_cmd("' + luaQuote(cmd) + '", { workspace = "' + id + ' silent" })'
}

if (typeof module !== "undefined") {
  module.exports = {
    LIMITS: LIMITS,
    emptyConfig: emptyConfig,
    exampleConfig: exampleConfig,
    cleanString: cleanString,
    workspaceId: workspaceId,
    normalizeApp: normalizeApp,
    appMinWidth: appMinWidth,
    normalize: normalize,
    parseConfig: parseConfig,
    serializeConfig: serializeConfig,
    cloneConfig: cloneConfig,
    findWorkspace: findWorkspace,
    hasAnyApps: hasAnyApps,
    appCount: appCount,
    workspacesWithApps: workspacesWithApps,
    nextFreeWorkspaceId: nextFreeWorkspaceId,
    appNames: appNames,
    setPromptOnLogin: setPromptOnLogin,
    saveWorkspace: saveWorkspace,
    removeWorkspace: removeWorkspace,
    saveApp: saveApp,
    removeApp: removeApp,
    moveWorkspace: moveWorkspace,
    moveApp: moveApp,
    launchPlan: launchPlan,
    planNeedsClients: planNeedsClients,
    filterRunning: filterRunning,
    classSet: classSet,
    isOpen: isOpen,
    monitorName: monitorName,
    commandWords: commandWords,
    webAppClass: webAppClass,
    guessClass: guessClass,
    stripFieldCodes: stripFieldCodes,
    searchApps: searchApps,
    dayPart: dayPart,
    openState: openState,
    clockMinutes: clockMinutes,
    loginMode: loginMode,
    launchOptions: launchOptions,
    monitorMap: monitorMap,
    SLOTS: SLOTS,
    hyprlandId: hyprlandId,
    parseMonitorBlocks: parseMonitorBlocks,
    blockOfId: blockOfId,
    hyprlandWorkspace: hyprlandWorkspace,
    routineWorkspaceFor: routineWorkspaceFor,
    placePlan: placePlan,
    hexAddress: hexAddress,
    parseOpenWindow: parseOpenWindow,
    moveWindowArg: moveWindowArg,
    closeWindowArg: closeWindowArg,
    moveWorkspaceArg: moveWorkspaceArg,
    focusWorkspaceArg: focusWorkspaceArg,
    swapWindowsArg: swapWindowsArg,
    resizeWindowArg: resizeWindowArg,
    tiledWindows: tiledWindows,
    arrangePlan: arrangePlan,
    fill: fill,
    luaQuote: luaQuote,
    dispatchArg: dispatchArg
  }
}
