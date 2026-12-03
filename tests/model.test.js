// Run with: node --test tests/
const test = require("node:test")
const assert = require("node:assert/strict")
const Model = require("../Model.js")

const v1File = JSON.stringify({
  workspaces: [
    { id: 4, label: "Comms", apps: [{ name: "WhatsApp", cmd: "omarchy-launch-webapp https://web.whatsapp.com/" }, { name: "Teams", cmd: "teams-for-linux --gtk-version=3" }] },
    { id: 1, label: "Browser", apps: [{ name: "Chromium", cmd: "chromium" }] }
  ]
})

test("a 1.0 config file loads unchanged, sorted, with the prompt on", () => {
  const config = Model.parseConfig(v1File)
  assert.equal(config.version, 2)
  assert.equal(config.promptOnLogin, true)
  assert.deepEqual(config.workspaces.map(w => w.id), [1, 4])
  assert.equal(config.workspaces[1].apps[1].cmd, "teams-for-linux --gtk-version=3")
  assert.equal(Model.appCount(config), 3)
})

test("a missing or empty file is an empty config, not the example", () => {
  assert.deepEqual(Model.parseConfig("").workspaces, [])
  assert.deepEqual(Model.parseConfig("   ").workspaces, [])
})

test("invalid JSON returns null so the file is never overwritten", () => {
  assert.equal(Model.parseConfig("{ not json"), null)
})

test("malformed entries are dropped instead of breaking the widget", () => {
  const config = Model.normalize({
    workspaces: [
      null,
      "x",
      { id: "2", label: 7, apps: "nope" },
      { id: 0, apps: [] },
      { id: 3.5, apps: [] },
      { id: '1", { workspace = "9', apps: [{ cmd: "evil" }] },
      { id: 5, apps: [null, { name: "No command" }, { cmd: "  " }, { cmd: "kitty --single-instance" }] },
      { id: 5, label: "dup", apps: [{ cmd: "foot" }] }
    ]
  })
  assert.deepEqual(config.workspaces.map(w => w.id), [2, 5])
  assert.equal(config.workspaces[0].label, "7")
  assert.deepEqual(config.workspaces[0].apps, [])
  assert.deepEqual(config.workspaces[1].apps.map(a => a.name), ["kitty", "foot"])
})

test("control characters and overlong strings are cleaned", () => {
  const app = Model.normalizeApp({ name: "a\nb", cmd: "echo hi\r\nrm -rf ~", class: "x".repeat(500) })
  assert.equal(app.name, "a b")
  assert.equal(app.cmd, "echo hi  rm -rf ~")
  assert.equal(app.class.length, Model.LIMITS.cls)
})

test("saveApp adds, edits in place, moves between workspaces and creates them", () => {
  let config = Model.parseConfig(v1File)
  let r = Model.saveApp(config, 0, -1, 4, { name: "Slack", cmd: "slack" })
  assert.equal(r.error, "")
  assert.deepEqual(Model.findWorkspace(r.config, 4).apps.map(a => a.name), ["WhatsApp", "Teams", "Slack"])

  r = Model.saveApp(r.config, 4, 0, 4, { name: "WhatsApp Web", cmd: "omarchy-launch-webapp https://web.whatsapp.com/", class: "chrome-web.whatsapp.com" })
  assert.equal(Model.findWorkspace(r.config, 4).apps[0].name, "WhatsApp Web")
  assert.equal(Model.findWorkspace(r.config, 4).apps[0].class, "chrome-web.whatsapp.com")

  r = Model.saveApp(r.config, 4, 1, 7, { name: "Teams", cmd: "teams-for-linux" })
  assert.equal(r.workspaceId, 7)
  assert.deepEqual(Model.findWorkspace(r.config, 4).apps.map(a => a.name), ["WhatsApp Web", "Slack"])
  assert.deepEqual(Model.findWorkspace(r.config, 7).apps.map(a => a.name), ["Teams"])
  assert.deepEqual(r.config.workspaces.map(w => w.id), [1, 4, 7])
})

test("saveApp rejects an empty command or a bad workspace", () => {
  const config = Model.parseConfig(v1File)
  assert.equal(Model.saveApp(config, 0, -1, 1, { name: "x", cmd: "  " }).error, "command")
  assert.equal(Model.saveApp(config, 0, -1, 0, { name: "x", cmd: "x" }).error, "workspace")
  assert.equal(Model.saveApp(config, 0, -1, 100, { name: "x", cmd: "x" }).error, "workspace")
})

test("saveWorkspace creates, renumbers and refuses a number in use", () => {
  const config = Model.parseConfig(v1File)
  let r = Model.saveWorkspace(config, 0, 2, "Terminal")
  assert.equal(r.error, "")
  assert.deepEqual(r.config.workspaces.map(w => w.id), [1, 2, 4])
  assert.equal(Model.saveWorkspace(r.config, 0, 4, "Again").error, "taken")
  assert.equal(Model.saveWorkspace(r.config, 2, 4, "Clash").error, "taken")
  r = Model.saveWorkspace(r.config, 4, 6, "Chat")
  assert.deepEqual(r.config.workspaces.map(w => w.id), [1, 2, 6])
  assert.equal(Model.findWorkspace(r.config, 6).apps.length, 2)
  assert.equal(Model.saveWorkspace(r.config, 6, 6, "Chat 2").error, "")
})

test("removing a workspace frees its number for reuse", () => {
  let config = Model.parseConfig(v1File)
  config = Model.removeWorkspace(config, 1)
  assert.equal(Model.nextFreeWorkspaceId(config), 1)
  assert.equal(Model.saveWorkspace(config, 0, 1, "Browser").error, "")
})

test("removeApp and moveApp", () => {
  let config = Model.parseConfig(v1File)
  const moved = Model.moveApp(config, 4, 1, -1)
  assert.equal(moved.index, 0)
  assert.deepEqual(Model.findWorkspace(moved.config, 4).apps.map(a => a.name), ["Teams", "WhatsApp"])
  assert.equal(Model.moveApp(config, 4, 0, -1).index, 0)
  config = Model.removeApp(config, 4, 0)
  assert.deepEqual(Model.findWorkspace(config, 4).apps.map(a => a.name), ["Teams"])
})

test("moveWorkspace swaps numbers with the neighbour, apps and name included", () => {
  const config = Model.normalize({ workspaces: [
    { id: 1, label: "Browser", apps: [{ cmd: "chromium" }] },
    { id: 3, label: "Editor", apps: [{ cmd: "code" }] },
    { id: 4, label: "Comms", apps: [{ cmd: "slack" }, { cmd: "teams" }] }
  ] })
  let r = Model.moveWorkspace(config, 4, -1)
  assert.equal(r.workspaceId, 3)
  assert.deepEqual(r.config.workspaces.map(w => [w.id, w.label, w.apps.length]), [[1, "Browser", 1], [3, "Comms", 2], [4, "Editor", 1]])

  r = Model.moveWorkspace(r.config, 3, -1)
  assert.equal(r.workspaceId, 1)
  assert.deepEqual(r.config.workspaces.map(w => w.label), ["Comms", "Browser", "Editor"])
  assert.deepEqual(r.config.workspaces.map(w => w.id), [1, 3, 4])

  assert.equal(Model.moveWorkspace(r.config, 1, -1).workspaceId, 1)
  assert.equal(Model.moveWorkspace(r.config, 4, 1).workspaceId, 4)
  assert.equal(Model.moveWorkspace(r.config, 9, 1).workspaceId, 9)
})

test("launchPlan covers everything, one workspace or one app", () => {
  const config = Model.parseConfig(v1File)
  assert.deepEqual(Model.launchPlan(config).map(j => j.name), ["Chromium", "WhatsApp", "Teams"])
  assert.deepEqual(Model.launchPlan(config, { workspaceId: 4 }).map(j => j.name), ["WhatsApp", "Teams"])
  assert.deepEqual(Model.launchPlan(config, { workspaceId: 4, appIndex: 1 }).map(j => j.name), ["Teams"])
})

test("filterRunning skips apps whose window class is already open", () => {
  const plan = [
    { workspaceId: 3, name: "VS Code", cmd: "code", cls: "Code" },
    { workspaceId: 1, name: "Chromium", cmd: "chromium", cls: "" }
  ]
  const r = Model.filterRunning(plan, ["code", "google-chrome"])
  assert.deepEqual(r.launch.map(j => j.name), ["Chromium"])
  assert.deepEqual(r.skipped.map(j => j.name), ["VS Code"])
  assert.equal(Model.planNeedsClients(plan), true)
})

test("dispatchArg quotes the command and rejects a bad workspace", () => {
  assert.equal(
    Model.dispatchArg('sh -c "echo \\"hi\\""', 3),
    'hl.dsp.exec_cmd("sh -c \\"echo \\\\\\"hi\\\\\\"\\"", { workspace = "3 silent" })'
  )
  assert.equal(Model.dispatchArg("chromium", '1", { x = "'), "")
  assert.equal(Model.dispatchArg("chromium", 0), "")
  assert.equal(Model.dispatchArg("", 1), "")
  assert.ok(!Model.dispatchArg("a\nb", 1).includes("\n"))
})

test("fill replaces placeholders in any order and keeps missing ones", () => {
  assert.equal(Model.fill("%2 de %1", "a", "b"), "b de a")
  assert.equal(Model.fill("its app", 1), "its app")
  assert.equal(Model.fill("%1 and %3", "x"), "x and %3")
})

test("guessClass finds the program, past env, and web apps' Chromium class", () => {
  assert.equal(Model.guessClass("chromium"), "chromium")
  assert.equal(Model.guessClass("/usr/bin/code --new-window"), "code")
  assert.equal(Model.guessClass("env GTK_THEME=Adwaita:light dbeaver"), "dbeaver")
  assert.equal(Model.guessClass("omarchy-launch-webapp https://web.whatsapp.com/"), "chrome-web.whatsapp.com__-Default")
  assert.equal(Model.guessClass("omarchy-launch-webapp https://app.slack.com/client/"), "chrome-app.slack.com__client-Default")
})

test("stripFieldCodes drops desktop-entry placeholders", () => {
  assert.equal(Model.stripFieldCodes("code %F"), "code")
  assert.equal(Model.stripFieldCodes("chromium --new-window %U"), "chromium --new-window")
  assert.equal(Model.stripFieldCodes("foo --name=%c-bar"), "foo --name=%c-bar")
  assert.equal(
    Model.stripFieldCodes("/usr/bin/flatpak run --command=teams-for-linux --file-forwarding com.github.IsmaelMartinez.teams_for_linux @@u %U @@"),
    "/usr/bin/flatpak run --command=teams-for-linux --file-forwarding com.github.IsmaelMartinez.teams_for_linux")
})

test("searchApps ranks name prefix, then name, then other words", () => {
  const apps = [
    { name: "Microsoft Teams", cmd: "teams" },
    { name: "Telegram", cmd: "telegram-desktop" },
    { name: "Alacritty", generic: "Terminal", cmd: "alacritty" },
    { name: "Teams for Linux", cmd: "teams-for-linux" }
  ]
  assert.deepEqual(Model.searchApps(apps, "te", 6).map(a => a.name), ["Telegram", "Teams for Linux", "Microsoft Teams", "Alacritty"])
  assert.equal(Model.searchApps(apps, "", 2).length, 2)
  assert.deepEqual(Model.searchApps(apps, "zzz", 6), [])
})

test("dayPart uses Elsewhen's bands and openState reads the routine", () => {
  assert.deepEqual([0, 4, 5, 11, 12, 17, 18, 23].map(Model.dayPart),
    ["night", "night", "morning", "morning", "afternoon", "afternoon", "evening", "evening"])
  assert.equal(Model.openState(0, 0), "empty")
  assert.equal(Model.openState(0, 6), "none")
  assert.equal(Model.openState(4, 6), "some")
  assert.equal(Model.openState(6, 6), "all")
})

test("loginMode honours atLogin, days and askUntil, and the 1.1 switch", () => {
  const wedMorning = new Date(2026, 11, 2, 8, 30)   // Wednesday
  const wedNoon = new Date(2026, 11, 2, 12, 0)
  const saturday = new Date(2026, 11, 5, 9, 0)
  assert.equal(Model.loginMode({}, true, wedMorning), "ask")
  assert.equal(Model.loginMode({}, false, wedMorning), "off")
  assert.equal(Model.loginMode({ atLogin: "start" }, false, wedMorning), "start")
  assert.equal(Model.loginMode({ atLogin: "bogus" }, true, wedMorning), "off")
  const weekdays = { atLogin: "ask", days: ["mon", "tue", "wed", "thu", "fri"], askUntil: "12:00" }
  assert.equal(Model.loginMode(weekdays, true, wedMorning), "ask")
  assert.equal(Model.loginMode(weekdays, true, wedNoon), "off")
  assert.equal(Model.loginMode(weekdays, true, saturday), "off")
})

test("launchOptions has gentle defaults and clamps", () => {
  assert.deepEqual(Model.launchOptions({}), { oneAtATime: true, intervalMs: 500, afterStart: 0 })
  assert.deepEqual(Model.launchOptions({ oneAtATime: false, intervalMs: 99999, afterStart: "3" }), { oneAtATime: false, intervalMs: 5000, afterStart: 3 })
})

test("workspaces keep a valid monitor and saveWorkspace sets or clears it", () => {
  let config = Model.normalize({ workspaces: [{ id: 4, monitor: "DP-3", apps: [] }, { id: 5, monitor: "bad name;", apps: [] }] })
  assert.equal(config.workspaces[0].monitor, "DP-3")
  assert.equal(config.workspaces[1].monitor, undefined)
  config = Model.saveWorkspace(config, 4, 4, "Comms", "eDP-1").config
  assert.deepEqual(Model.monitorMap(config), { "4": "eDP-1" })
  config = Model.saveWorkspace(config, 4, 4, "Comms", "").config
  assert.deepEqual(Model.monitorMap(config), {})
  assert.equal(Model.saveWorkspace(config, 4, 4, "Comms").config.workspaces[0].monitor, undefined)
})

test("window events and dispatch arguments are validated", () => {
  assert.deepEqual(Model.parseOpenWindow("80864f60,2,chrome-web.whatsapp.com__-Default,WhatsApp, the app"),
    { address: "0x80864f60", workspace: "2", cls: "chrome-web.whatsapp.com__-Default" })
  assert.equal(Model.parseOpenWindow("nothex,2,x,y"), null)
  assert.equal(Model.moveWindowArg("80864f60", 4), 'hl.dsp.window.move({ workspace = "4", follow = false, window = "address:0x80864f60" })')
  assert.equal(Model.closeWindowArg("0xabc"), 'hl.dsp.window.close({ window = "address:0xabc" })')
  assert.equal(Model.closeWindowArg('x" })'), "")
  assert.equal(Model.moveWorkspaceArg(4, "DP-3"), 'hl.dsp.workspace.move({ workspace = "4", monitor = "DP-3" })')
  assert.equal(Model.moveWorkspaceArg(4, 'DP-3" })'), "")
  assert.equal(Model.focusWorkspaceArg(3), 'hl.dsp.focus({ workspace = "3" })')
  assert.equal(Model.isOpen("Code", Model.classSet(["code"])), true)
})

test("exampleConfig is valid and has apps", () => {
  const config = Model.exampleConfig()
  assert.ok(Model.hasAnyApps(config))
  assert.deepEqual(Model.normalize(config), config)
})

// Omarchy 4.6 numbers each monitor's workspaces 1-10 in a block of ten.
const blocksFile = "0\t\teDP-1\n1\t\tLG Electronics LG HDR 4K 0x01010101\n4\tDP-3\tAOC 27G2G4 0x0000001E\n"

test("parseMonitorBlocks keeps only plugged-in monitors", () => {
  assert.deepEqual(Model.parseMonitorBlocks(blocksFile), { "DP-3": 4 })
  assert.deepEqual(Model.parseMonitorBlocks(""), {})
  assert.deepEqual(Model.parseMonitorBlocks("x\tDP-1\tfoo\n2\teDP-1\n"), {})
})

test("hyprlandWorkspace puts 1-10 in the monitor's block", () => {
  assert.equal(Model.hyprlandWorkspace(1, 4), 41)
  assert.equal(Model.hyprlandWorkspace(10, 4), 50)
  assert.equal(Model.hyprlandWorkspace(3, 0), 3)
  assert.equal(Model.hyprlandWorkspace(5, undefined), 5)
  assert.equal(Model.hyprlandWorkspace(23, 4), 23)
  assert.equal(Model.hyprlandWorkspace(0, 4), 0)
  assert.equal(Model.blockOfId(41), 4)
  assert.equal(Model.blockOfId(10), 0)
  assert.equal(Model.blockOfId(11), 1)
})

test("placePlan sends each job to its monitor's block", () => {
  const config = Model.normalize({ workspaces: [
    { id: 1, apps: [{ name: "Chromium", cmd: "chromium" }] },
    { id: 5, monitor: "eDP-1", apps: [{ name: "DBeaver", cmd: "dbeaver" }] }
  ] })
  const blockFor = (monitor) => monitor === "eDP-1" ? 0 : 4
  const placed = Model.placePlan(Model.launchPlan(config), config, blockFor)
  assert.deepEqual(placed.plan.map(j => [j.name, j.routineId, j.workspaceId]), [["Chromium", 1, 41], ["DBeaver", 5, 5]])
  assert.deepEqual(placed.monitors, { "5": "eDP-1" })
  assert.match(Model.dispatchArg("chromium", placed.plan[0].workspaceId), /workspace = "41 silent"/)
  assert.equal(Model.focusWorkspaceArg(100), 'hl.dsp.focus({ workspace = "100" })')
})

test("minWidth is kept in range and survives an edit from the panel", () => {
  assert.equal(Model.appMinWidth(1116), 1116)
  assert.equal(Model.appMinWidth("900"), 900)
  assert.equal(Model.appMinWidth(50), 0)
  assert.equal(Model.appMinWidth(99999), 0)
  assert.equal(Model.appMinWidth("wide"), 0)
  const config = Model.normalize({ workspaces: [{ id: 4, apps: [
    { name: "WhatsApp", cmd: "omarchy-launch-webapp https://web.whatsapp.com/", minWidth: 1116 },
    { name: "Teams", cmd: "teams", minWidth: 10 }
  ] }] })
  assert.equal(config.workspaces[0].apps[0].minWidth, 1116)
  assert.equal(config.workspaces[0].apps[1].minWidth, undefined)
  // The editor has no minWidth field: renaming keeps it.
  const edited = Model.saveApp(config, 4, 0, 4, { name: "Zap", cmd: "omarchy-launch-webapp https://web.whatsapp.com/" })
  assert.equal(edited.config.workspaces[0].apps[0].name, "Zap")
  assert.equal(edited.config.workspaces[0].apps[0].minWidth, 1116)
})

test("tiledWindows keeps the shown, tiled windows of one workspace", () => {
  const clients = [
    { address: "0xa", class: "zap", workspace: { name: "44" }, at: [965, 32], size: [949, 1042], floating: false, hidden: false, mapped: true, fullscreen: 0 },
    { address: "0xb", class: "teams", workspace: { name: "44" }, at: [6, 32], size: [949, 1042], floating: false, hidden: false, mapped: true, fullscreen: 0 },
    { address: "0xc", class: "float", workspace: { name: "44" }, at: [100, 100], size: [400, 300], floating: true, hidden: false, mapped: true, fullscreen: 0 },
    { address: "0xd", class: "other", workspace: { name: "41" }, at: [6, 32], size: [1908, 1042], floating: false, hidden: false, mapped: true, fullscreen: 0 }
  ]
  assert.deepEqual(Model.tiledWindows(clients, "44").map(w => w.address), ["0xa", "0xb"])
  assert.deepEqual(Model.tiledWindows(clients, 41).map(w => w.cls), ["other"])
  assert.deepEqual(Model.tiledWindows("nope", "44"), [])
})

test("arrangePlan puts the routine's apps in order, then gives one its width", () => {
  const rank = { zap: 0, teams: 1 }
  const minWidth = { zap: 1116 }
  const rankOf = (cls) => cls in rank ? rank[cls] : -1
  const minWidthOf = (cls) => minWidth[cls] || 0
  const teams = { address: "0xb", cls: "teams", x: 6, y: 32, width: 949, height: 1042 }
  const zap = { address: "0xa", cls: "zap", x: 965, y: 32, width: 949, height: 1042 }

  // WhatsApp reopened, so Hyprland put it on the right: swap, then widen the
  // left place, where WhatsApp now is.
  let plan = Model.arrangePlan([zap, teams], rankOf, minWidthOf)
  assert.deepEqual(plan.swaps, [["0xb", "0xa"]])
  assert.deepEqual(plan.resize, { address: "0xa", width: 1116, height: 1042 })
  assert.equal(Model.swapWindowsArg(plan.swaps[0][0], plan.swaps[0][1]),
    'hl.dsp.window.swap({ window = "address:0xb", with = "address:0xa" })')
  assert.equal(Model.resizeWindowArg("0xa", 1116, 1042),
    'hl.dsp.window.resize({ x = 1116, y = 1042, window = "address:0xa" })')

  // Already in order and wide enough: nothing to do.
  plan = Model.arrangePlan([{ ...zap, x: 6, width: 1116 }, { ...teams, x: 1132, width: 782 }], rankOf, minWidthOf)
  assert.deepEqual(plan, { swaps: [], resize: null })

  // The app with a minimum on the right: the left one gives way.
  plan = Model.arrangePlan([{ ...teams, cls: "zap2" }, { ...zap, cls: "teams2" }],
    (cls) => ({ zap2: 0, teams2: 1 })[cls], (cls) => cls === "teams2" ? 1200 : 0)
  assert.deepEqual(plan.swaps, [])
  assert.deepEqual(plan.resize, { address: "0xb", width: 698, height: 1042 })

  // Windows the routine doesn't have keep their place; the routine's apps
  // are sorted among the places they hold.
  const term = { address: "0xc", cls: "foot", x: 6, y: 32, width: 949, height: 1042 }
  assert.deepEqual(Model.arrangePlan([term, zap], rankOf, () => 0), { swaps: [], resize: null })
  plan = Model.arrangePlan([
    { ...teams, width: 600 }, { ...term, x: 612, width: 600 }, { ...zap, x: 1218, width: 696 }
  ], rankOf, () => 0)
  assert.deepEqual(plan.swaps, [["0xb", "0xa"]])
  // None of them in the routine: leave the workspace alone.
  assert.deepEqual(Model.arrangePlan([term, { ...term, address: "0xd", x: 965 }], () => -1, () => 0), { swaps: [], resize: null })

  // Three windows: order only, read left to right, then top to bottom.
  const a = { address: "0x1", cls: "c", x: 6, y: 32, width: 949, height: 1042 }
  const b = { address: "0x2", cls: "a", x: 965, y: 32, width: 949, height: 517 }
  const c = { address: "0x3", cls: "b", x: 965, y: 557, width: 949, height: 517 }
  plan = Model.arrangePlan([c, a, b], (cls) => ({ a: 0, b: 1, c: 2 })[cls], () => 5000)
  assert.deepEqual(plan.swaps, [["0x1", "0x2"], ["0x1", "0x3"]])
  assert.equal(plan.resize, null)
})

test("routineWorkspaceFor finds the routine workspace in any monitor's block", () => {
  const config = Model.normalize({ workspaces: [
    { id: 4, label: "Comms", apps: [{ name: "WhatsApp", cmd: "zap" }] },
    { id: 14, label: "Own id", apps: [{ name: "X", cmd: "x" }] }
  ] })
  assert.equal(Model.routineWorkspaceFor(config, "44").label, "Comms")
  assert.equal(Model.routineWorkspaceFor(config, 4).label, "Comms")
  assert.equal(Model.routineWorkspaceFor(config, "14").label, "Own id")
  assert.equal(Model.routineWorkspaceFor(config, "49"), null)
  assert.equal(Model.routineWorkspaceFor(config, "special:magic"), null)
  assert.equal(Model.routineWorkspaceFor(null, "44"), null)
})

test("greetings fit the panel's title line", () => {
  // The hero title is one line beside the at-login switch: about 24
  // characters of the monospace title font before it's cut off.
  const fs = require("node:fs")
  const path = require("node:path")
  const dir = path.join(__dirname, "..", "i18n")
  for (const file of fs.readdirSync(dir).filter(f => f.endsWith(".json"))) {
    const catalog = JSON.parse(fs.readFileSync(path.join(dir, file), "utf8"))
    for (const [key, value] of Object.entries(catalog)) {
      if (!key.startsWith("greet.") && key !== "hero.title") continue
      assert.ok([...value].length <= 24, `${file} ${key} is ${[...value].length} characters: ${value}`)
    }
  }
})
