# Omastart

An Omarchy bar widget that opens your daily work apps, each one on its own
configured workspace, no clicking through window after window. After you
log in it asks once whether to start them, and in the evening it offers to
close them.

![Omastart starting a routine: the panel opens three apps on their workspaces, and a reopened terminal snaps back to its place on the left](docs/demo.gif)

## Install

```sh
omarchy plugin add https://github.com/diegovrocha/omarchy-omastart.git --enable
```

## Usage

Click the lightning bolt in the bar (filled once you have apps, outlined
while empty), or run `omarchy-shell io.github.diegovrocha.omastart open`.
It shows ✓ for a moment once the routine is open.

![The bolt in the bar, and the check it shows once the routine is open](docs/bar-icon.png)

![The Omastart panel: five workspaces, five of six apps open](preview.png)

- The panel greets you by the time of day and shows what is already open:
  ● open, ○ not open, per app and per workspace.
- The main button opens **what isn't open yet** ("Start work apps" when
  nothing is, "Open the 2 missing" when some are).
  In the evening, with apps open, it offers **End the day** instead, which
  closes the routine's windows after asking (each app may still ask to save).
- A workspace row opens just that workspace; an app row opens that app,
  even if it's already open, for a second window.
- **+ Add app** searches the installed apps (the ones Omarchy's menu lists):
  pick one and it's added with its name, command and window class.
  "Type the command by hand" takes any command instead.

  ![Adding an app by searching the installed ones](docs/add-app.png)

- **+ New workspace** picks a number, a name and, optionally, the monitor the
  workspace belongs on.
- Move workspaces and apps with the arrows on their rows. The list follows
  Hyprland's workspace numbers, so moving a workspace swaps numbers with its
  neighbour.
- Removing an app or a workspace, and ending the day, always ask first.

The panel is keyboard-driven, like Omarchy's own panels:

| Key | Does |
|---|---|
| `j` `k` / arrows | move |
| `Enter` / `Space` | run the button, expand a workspace, or open an app |
| `l` / `h` | expand / collapse a workspace |
| `o` | open the current workspace's apps |
| `e` | edit the workspace or app |
| `a` | add an app to the current workspace |
| `n` | new workspace |
| `q` | end the day |
| `x` / `Delete` | remove (asks first) |
| `Ctrl+j` `Ctrl+k` | move the app or workspace down / up |
| `Tab` | next panel in the bar |
| `Esc` | close (or cancel a form) |

### Starting

Apps start one at a time, half a second apart, so login doesn't choke. The
bolt pulses and counts while they start, shows ✓ when they're done, and a
notification says what happened.

Each app opens on its workspace of the monitor the workspace names, or of
the focused monitor: workspace 1 is the first in the bar, whatever number
Hyprland gives it underneath.

An app that hands its launch to an instance that's already running (a web
app opening in an open Chromium, VS Code, an Electron app in the tray)
creates its window on whatever workspace you're on. Omastart watches for
each app's first window and moves it to its workspace, and moves a
workspace to its monitor once it has a window. This works for apps whose
window class it knows: their own **Window class**, the class their desktop
entry declares, or a guess from the command (the program's name, or a web
app's Chromium class). Find a class with `hyprctl clients`.

### Order on screen

Hyprland puts every new window on the right (or below), so an app you
reopen lands after the others. On the routine's workspaces in tiling mode,
Omastart keeps its apps in the routine's order: left to right, then top to
bottom. When one of them opens or moves in, it swaps them back into place.
Windows that aren't in the routine keep the place you gave them. An app can
also ask for a minimum width beside another window with `minWidth` in the
routine file, so WhatsApp keeps room for contact names. Scrolling and
floating workspaces are left alone.

![A terminal that comes first in the routine is reopened, lands on the right, and moves back to the left at its minimum width](docs/order.gif)

### After login

Once per boot, a few seconds after you log in, a notification asks
**Start your work day?** (or the greeting for the time) with **Start**,
**Edit** and **Not today**. The **at login** switch at the top of the panel
turns it off and on. Restarting the shell never asks again in the same boot.

## Options

The panel keeps only what you use every day. The rest lives in the widget's
entry in `~/.config/omarchy/shell.json`, the same place the clock keeps its
format:

```json
{
  "id": "io.github.diegovrocha.omastart",
  "atLogin": "ask",
  "days": ["mon", "tue", "wed", "thu", "fri"],
  "askUntil": "12:00",
  "oneAtATime": true,
  "intervalMs": 500,
  "afterStart": 3,
  "showCount": false
}
```

| Option | Does |
|---|---|
| `atLogin` | `"ask"`, `"start"` (open without asking) or `"off"`; the panel's switch sets `"ask"` or `"off"` |
| `days` | only these days (`sun` … `sat`); all when left out |
| `askUntil` | after this time, login does nothing |
| `oneAtATime` / `intervalMs` | start apps one by one, this far apart (default on, 500 ms) |
| `afterStart` | the workspace to go to when they're done; left out, you stay where you are |
| `showCount` | show "4/6" (open / total) next to the bolt |

## Scripting

```sh
omarchy-shell io.github.diegovrocha.omastart open             # also: close, toggle
omarchy-shell io.github.diegovrocha.omastart launch           # open what isn't open
omarchy-shell io.github.diegovrocha.omastart launchWorkspace 4
omarchy-shell io.github.diegovrocha.omastart endDay           # close the routine's windows
omarchy-shell io.github.diegovrocha.omastart prompt           # show the login prompt now
```

## The routine file

Workspaces and apps are saved to `~/.local/state/omarchy/settings/omastart.json`
and survive plugin updates. Files from 1.0 and 1.1 load as they are.

```json
{
  "version": 2,
  "workspaces": [
    { "id": 4, "label": "Comms", "monitor": "eDP-1", "apps": [
      { "name": "WhatsApp", "cmd": "omarchy-launch-webapp https://web.whatsapp.com/", "minWidth": 1116 },
      { "name": "Slack", "cmd": "slack", "class": "Slack" }
    ] }
  ]
}
```

Workspace numbers go from 1 to 99. 1 to 10 are the workspaces the bar shows:
Omarchy gives every monitor its own 1-10, which Hyprland numbers in a block
of ten per monitor (the laptop panel 1-10, the next monitor 11-20, and so
on), so workspace 3 opens on the third workspace of the monitor it names, or
of the focused monitor, the way Super + 3 does. Higher numbers are taken as
Hyprland's own. If the file isn't valid JSON, the panel says so and leaves
it alone rather than overwriting it.

`minWidth` (pixels, 200 to 8000) is the narrowest an app gets when it shares
a tiled workspace with one other window side by side. The panel doesn't
show it, and keeps it when you edit the app.

### Command examples

| App | Command |
|---|---|
| Chromium | `chromium` |
| VS Code | `code` |
| A web app | `omarchy-launch-webapp https://web.whatsapp.com/` |
| Herdr | `omarchy-launch-terminal-herdr` |
| An app needing a specific GTK theme | `env GTK_THEME=Adwaita:light dbeaver` |

## Language

The panel follows the language picked under Setup > Region > Language,
live. It ships English and Brazilian Portuguese in `i18n/`; add a language
by dropping in another `<code>.json` with the same keys (anything missing
falls back to English).

## Remove

```sh
omarchy plugin remove io.github.diegovrocha.omastart
```

Your routine stays in `~/.local/state/omarchy/settings/omastart.json`;
delete that file too if you want a clean slate.

## Development

```sh
omarchy plugin validate .
node --test tests/*.test.js
omarchy-restart-shell   # load your edits
```

- `Service.qml` runs once per shell: what happens after login, IPC, and the
  launcher every monitor's icon follows.
- `BarWidget.qml` is the icon and panel, one copy per monitor.
- `Launcher.qml` starts apps, places their windows and ends the day;
  `AppIndex.qml` knows the installed apps and their window classes.
- `ConfigStore.qml` shares the routine file; `EntrySettings.qml` reads the
  options from `shell.json` for the service.
- `Model.js` holds the data logic and is what the tests cover.
