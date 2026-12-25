# Where plugins run

The shell runs plugins outside of itself, in worker processes, and holds each to its permissions. Nothing changes for a plugin: the same QML, the same imports, the same `plugin.json`. The shell decides where a plugin runs when it loads it.

A plugin outside of the shell cannot crash or stall the shell and cannot reach into the shell's own objects. What it draws shows in the shell as before. What it can reach of your computer is what its permissions say, and nothing else exists for it: not your files, not the network, not the session bus, not the programs on your system.

There is no setting that turns this off. A plugin that has to run inside the shell needs your permission for that like for anything else, one plugin at a time.

## Permissions

A plugin wants the permissions its manifest declares in `permissions`, and the ones the shell finds in its code: its QML, its JavaScript, and the shell and Python scripts it runs. Both are the author's word, so neither is trusted. What counts is what you allowed.

Each permission is for one thing: a folder, a service, what one kind of command does. A plugin that restarts containers asks for that, and is still without your files, the network and every other program.

- When you enable a plugin that wants any of the permissions below, the shell asks, listing them. You can also enable it without them, if it runs at all without them.
- Programs that take full access (`run:<program>`, below) are not asked about then, even if the code has them: the question names them, its switch is off, and the shell asks when the plugin runs one.
- A running plugin that does something it is not allowed is not refused outright: what it does waits, and the shell asks you. See [Asking](#asking).
- A plugin has what it wants only as far as you allowed it. If an update makes it want more, it keeps running on what it had, a notice says so, and the plugin's page in Settings has a switch for each permission.
- A plugin that only runs inside the shell, or whose manifest lists its own [grants](#confined-plugins), does not run until you allowed that.
- Plugins that were enabled, or had a widget placed, before the shell kept this record are allowed what they want without being asked, also to run inside the shell if they need that. Where workers cannot be started, that waits until they can. One that was allowed everything when there was one permission for all commands is allowed what it wants by the ones above instead, once.
- What you allowed is kept for the plugin in the directory it is in, until you uninstall it. A plugin somewhere else that uses the same id has none of it, and an update cannot change a plugin's id to one the shell keeps something for.

| permission | what the shell lets the plugin do |
| --- | --- |
| `use:<what>` | Command lines that do one thing, each option of them known: `use:brightness`, `use:power-profile`, `use:power` (lock, suspend, shut down), `use:networks`, `use:bluetooth`, `use:services`, `use:containers`, `use:drives`, `use:phone`, `use:screenshot`, `use:record-screen`, `use:record-sound`, `use:play` (videos and music), `use:paste` (press the paste keys), `use:devices`, `use:modem`, `use:calendar`, `use:audio-effects`, `use:virtual-machines`, `use:container-cleanup`, `use:terminal-sessions`. `CONTROL` in `Common/PluginCommands.js` is the list. |
| `fs:<path>:read`, `fs:<path>:write` | Read, or read and change, one file or folder of yours, like `fs:~/.config/niri:read`. Only a folder can be changed. |
| `dbus:<bus>:<service>` | Call one service on the `session` or `system` bus through `DMSService.dbus*`, like `dbus:session:org.clight.clight`. |
| `secret:<name>=<value>` | Read, replace and delete the passwords that are saved under that. A plugin that saves one for each of several accounts under the same name reaches them all. |
| `run:<program>` | Run a program outside of the sandbox with any options. `run:administrator` is for `sudo`, `pkexec` and the like, `run:terminal` for every terminal, `run:typing` for programs that press keys and click for you. Full access. |
| `process` | Run any command outside of the sandbox, for plugins whose commands you write yourself. Full access. |
| `network` | Https on port 443 to public hosts, through the shell. |
| `local_network` | The network without those limits: this computer, devices on your network, other ports, plain http. The plugin is on the host's network. |
| `filesystem_read` | Read your Documents, Downloads, Pictures, Music, Videos and Desktop folders. |
| `filesystem_write` | Read and change those folders. |
| `clipboard_read` | Read the clipboard, and what was copied before, from the clipboard history. |
| `apps` | Start installed applications by their launcher entry or their name, without options, and open a folder in a file manager. |
| `camera` | Use the cameras that are there when its worker starts. |
| `notifications_read` | Read the notifications, shown and past, and dismiss them (`NotificationService`). |
| `processes` | See the running programs with their command lines (`DgopService.allProcesses`, `ss -p`). |
| `appearance` | Change the colors, light or dark, and night mode's warmth (`Theme.setDesiredTheme()`, `Theme.setLightMode()`, `SessionData.setNightMode*()`). |
| `microphone` | Mute, unmute and set the level of the microphone. |
| `notepad` | Read the file and text open in the notepad. Only the plugin with the id `dankNotepadModule` wants it: the notepad shows that plugin what is open, for its preview. |
| `compositor` | Control your windows: focus, move, resize and close them, and switch workspaces, through `hyprctl dispatch`, `niri msg action`, `swaymsg` or the shell's services. Reading what the compositor says needs no permission. |
| `windows` | Open panels and overlays of its own, anywhere and over everything else, which can take the keyboard while open. Such a window can be made to look like one of the shell's, so while one of a plugin's windows can take the keyboard the shell draws the plugin's name at the top of each of them, where the plugin cannot draw. Margins of such windows are not below 0 and they are no larger than the screen. |

Running inside the shell is shown as a permission too ("Run inside the shell"), because there nothing can be kept from a plugin.

`process`, `shell_execute`, `dbus` and `filesystem_all` in a manifest say too little to ask about, and count for nothing: the shell asks for what the code does.

### Full access

Some permissions are enough to reach everything your account can, whatever the rest says. The question, the plugin list and the plugin's page call that "Full access":

- `run:<program>`, `process` and running inside the shell.
- Changing a hidden folder: what programs find there is often a command. A folder in `~/.config`, `~/.local` or `~/.cache` with the plugin's own name is not one of these, unless a program here has that name.
- Reading where keys and passwords are kept, like `~/.ssh` or a browser's profile, and folders that have those in them, like `~/.config`. For a folder that signs you in with one service, like `~/.config/gh`, the question says that instead.
- A service that does anything it is asked, like systemd's, or that the shell does not know (`NARROW_BUS_NAMES` in `Common/PluginGrants.js` has the ones it does).

A plugin with one of them keeps the rest of its sandbox, so what it does not set out to reach that one way stays out of its reach. Only with `process` does it get your home directory and the network directly.

The other two levels are "Sandboxed" and "Sandboxed, with extra access".

Without any of them a plugin can still draw, keep its own settings and state, put text on the clipboard, show toasts and notifications, and read and use what the shell's services know: the volume, the battery, the media players, the open windows and their titles, the network's name, the weather. It can change the output volume, the brightness, Do Not Disturb and what is playing. It has a home directory that is not yours: what it writes under `~` or the shell's `Paths` lands in `plugin-homes` in the shell's data directory and stays there.

### Asking

Any plugin can come to need more while it runs, and nothing has to be done for it in the plugin: a command, a call of one of the shell's services, a D-Bus call through `DMSService`, reading the clipboard or a request made through the shell waits while you are asked, and goes on if you allow it. In a plugin that shares a worker it fails even then, because the shell cannot tell for certain which of the plugins it came from: the plugin is loaded again with what you allowed, and you may have to repeat what you did.

- For what a permission above covers, the shell asks for that permission.
- For any other command line of a program the shell knows, it asks for that line as it is, and shows all of it. The last answer allows the program with any options, which is `run:<program>`. Characters that could be mistaken for others are shown by their number. Such a line runs as you, outside of the sandbox, and gets no input from the plugin.
- "Allow until the shell restarts" and "Always allow" hold for that permission, or for that one command line. Only a line of a kind known to do the same every time can be allowed for good (`LASTING` in `Common/PluginCommands.js`), like `hyprctl reload` or `nmcli radio wifi off`: what another one does can change.
- "Don't allow" is remembered. Closing the prompt refuses until the shell restarts. The plugin's page has a switch for each permission that was asked for, and lists the command lines you allowed and refused, where you can take either back.
- A file you choose for a plugin in the shell's file browser, or in a dialog of `zenity` or `kdialog`, is the plugin's to read from then on, without another question. It is there at the path the plugin is told. A folder is the plugin's too, once nothing of the plugin is open: it starts again for that, as it does for a file outside of your home directory or one over 256 MB.
- What gives more than one file does, like a key in `~/.ssh`, is asked about after you choose it, and the plugin is told of it only if you allow it. The shell's own files are not handed over.
- A file you choose to save to gets what the plugin writes to it, for as long as the plugin runs. It is the only file the plugin changes that way. A dialog opens in a folder and never with a file chosen already, and asks before a file is replaced.
- One whose path you write in the plugin's settings is asked about.
- A plugin asks 4 times in a row at most, and then once every two minutes. Plugins that share a worker ask 6 times in a row between them, and then once a minute. A plugin whose manifest lists its own [grants](#confined-plugins) can be asked about single command lines, not about permissions.
- Nothing in the prompt can be pressed in its first moment, so that what you were typing or clicking does not answer it. While it is open, the windows of plugins without `process` are hidden.
- A question goes away with the plugin that asked it.

A plugin that is given a permission, or a command line while it shares a worker, is loaded again a moment later, once what you allowed is done, in a worker that has it.

A plugin can ask by itself, when the user turns something on that needs it for example:

```qml
PluginService.requestPermission(pluginId, "network", granted => {
    // Loaded again soon, with it, if it was granted just now.
});
```

`in_shell` and `notepad` cannot be asked for. What needs the plugin's worker to be another one (the network for `XMLHttpRequest`, files, windows of its own) is not noticed while the plugin runs: the shell finds most of it in the code. Declare what it does not find, or ask for it.

### Commands

A plugin runs commands as usual, with `Process`, `Quickshell.execDetached`, `Proc.runCommand` and its own scripts:

- They run inside its sandbox, where they reach what the plugin reaches: the system's programs, its own home directory, `/sys`, the folders it was allowed, and the network only through the shell if it has `network`. Shells, interpreters, `mkdir`, `cat`, `jq`, `curl` and the like work as expected, and no permission is needed for them.
- Some programs mean nothing in a sandbox because they talk to the session or the system. The shell runs those, also when a script in the sandbox calls one: the program is there under its usual name and passes the call on. The shell looks at each command line by itself.
- A fixed set of command lines runs for every plugin: notifications (`notify-send`, `dms notify`), the clipboard (`wl-copy`; `wl-paste` with `clipboard_read`), opening a public https address with `network`, the shell's own IPC for showing its panels and for media, volume and brightness (`dms ipc call ...`), media players (`playerctl`), reading the compositor (`hyprctl`, `niri msg`, `swaymsg -t get_*`) and controlling windows and workspaces with `compositor` (in Hyprland's Lua form too, `hl.dsp.focus({ workspace = 3 })`, with plain values), audio (`pactl`, `wpctl`, `pamixer`; what changes a microphone with `microphone`), and read-only queries of brightness, the network, bluetooth, systemd, disks, sensors, the GPU, and package and container lists. No rule lets a command start another program, read or write a file other than the plugin's, change the system's configuration, lock the session or turn a screen off, and none without `compositor` closes a window.
- The command lines of `use:<what>` run with that permission.
- Any other command line of those programs is asked about, or runs with `run:<program>`. The plugin's page lists what was refused.

`Common/PluginCommands.js` is the list. Each rule names every option it takes; a command line with any other option, or one written in another way, does not fit it. The program is the one of that name on the system: a file of the plugin's own with such a name runs inside the sandbox like any other. It gets nothing of the plugin's environment, and input only if it is a program that takes data, like `wl-copy`. One started detached ends after a minute, and with the plugin's worker; pages and applications stay open, and 6 a minute at most open.

A file that is named in a command line the shell runs, like the picture of `wl-copy < file` or where `grim` saves a screenshot, is the plugin's file of that name. The shell opens it in the plugin's sandbox and hands the program what it opened, so no path of yours can be reached that way.

`use:paste` presses the paste keys, or types a text of one line (`wtype`): it cannot press Enter or any other key. If the plugin put text on the clipboard that could do something by itself where it is pasted, like a line break in a terminal, the shell asks first.

A program the shell does not know runs inside the sandbox too, and may not find what it needs there. The plugin's page has a switch for `process` then, "Run any command".

Code that hides what it uses from the shell is not found and gets no permission for it. Other names in `permissions` are shown and change nothing.

## Workers

A worker is a process, started by the shell through Bubblewrap. Plugins with the same access share one where sharing gives none of them anything:

- All plugins with `process` share one worker. Each of them reaches everything already.
- Plugins without the network share a worker with the plugins that have exactly the same permissions. They can read each other's settings and files, and have no way to send them anywhere.
- A plugin with `network`, `local_network` or a permission for one folder, service or program has a worker of its own, so that no other plugin can use what it was allowed or send off what it keeps.
- A plugin whose manifest lists [grants](#confined-plugins) has a worker of its own, and so has one you set "Keep in a process of its own" for.

A fault in one plugin stops the worker it is in. The shell starts it again, a few times; then the plugins in it are stopped until you reload them. When a plugin's files change and it is reloaded, the worker it is in starts again, because its engine keeps the code it loaded; the other plugins in it start again with it.

## Which plugins run in a worker

When a plugin loads, the shell reads what its code mentions, without running it. The plugin runs in a worker unless one of these holds. Then it can only run inside the shell, and does not run at all until that is allowed, when you enable it or on its page in Settings:

- It uses something of the shell that a worker does not have. A worker has stand-ins for the parts of the shell that plugins use most, not for all of them. The plugin's page in Settings names what it was.
- Workers cannot be started on this system: `bwrap` (Bubblewrap) is missing, unprivileged user namespaces are off, or the installed dux-qt-runtime has no worker support. This is true of every plugin then, and the shell says so once, and in Settings under Plugins, Manage Registries.
- You turned on "Run inside the shell" on the plugin's page.

Inside the shell nothing is enforced: the plugin has full access whatever it declares, and its page says so. `sandboxed_plugins_only` in `cli-policy.json` stops user plugins that would run inside the shell from loading.

What a worker has:

| import | what is there |
| --- | --- |
| `qs.Common` | `Theme`, `SettingsData`, `SessionData`, `I18n`, `Paths`, `Proc`, `Timing` and the animation helpers |
| `qs.Services` | `PluginService`, `ToastService`, `PopoutService`, `DMSService` for D-Bus, `AppSearchService`, `AudioService`, `BatteryService`, `BluetoothService`, `BrightnessService`, `CalendarService`, `CavaService`, `ClipboardService`, `CompositorService`, `DesktopWidgetRegistry`, `DgopService`, `DisplayService`, `DMSNetworkService`, `IdleService`, `IslandActivityService`, `MangoService`, `MediaAccentService`, `MprisController`, `MuxService`, `NetworkService`, `NightModeService`, `NiriService`, `NotificationService`, `PowerProfileWatcher`, `PrivacyService`, `SessionService`, `SystemUpdateService`, `TailscaleService`, `TrackArtService`, `TrashService`, `VPNService`, `WeatherService`, `WlrOutputService` |
| `qs.Modules.Plugins` | `PluginComponent`, `PopoutComponent`, `DesktopPluginComponent`, `DashTabComponent`, `DashCardComponent`, `PluginSettings` and the `*Setting` components |
| `qs.Widgets`, `qs.DCommon.Widgets`, `qs.DCommon.Common` | the widgets that do not open windows of their own, and `DOSD`, `DSlideout`, `DContextMenu` and `DTooltip` |
| `qs.Modules.DDash`, `qs.Modals.FileBrowser` | what a dash tab and a file picker need |
| `qs.Modules.Settings.Widgets`, `qs.Modules.ControlCenter.Widgets`, `qs.Modals.Common` | the rows and cards of settings pages, what a control center tile and its detail page are made of, and the dialogs |
| `Quickshell`, `Quickshell.Io`, `Quickshell.Widgets`, `QtQuick` | as usual |
| `Quickshell.Services.Mpris`, `Quickshell.Services.UPower`, `Quickshell.Services.Pipewire`, `Quickshell.Hyprland`, `ToplevelManager`, `IdleMonitor` and `IdleInhibitor` of `Quickshell.Wayland` | stand-ins with what the shell knows of the players, batteries, audio nodes, workspaces, windows and whether you are away (after 5 seconds at least) |

What keeps a plugin inside the shell today:

- What asks your compositor directly: `ScreencopyView` and `ShortcutInhibitor` from `Quickshell.Wayland`, and the lock screen (`WlSessionLock`). `PanelWindow`, `FloatingWindow` and `PopupWindow` work; panels need the `windows` permission.
- The session's services used directly, where there is no stand-in: `Quickshell.I3`, the system tray, notifications and PAM of `Quickshell.Services`, the links and peak levels of `Quickshell.Services.Pipewire`, and `GlobalShortcut` of `Quickshell.Hyprland`. A worker has no session bus and no compositor socket.
- A shell singleton without a stand-in, such as `LyricsService`, or a function of one that its stand-in lacks, such as most of `SettingsData`'s setters. A function that the plugin looks for first (`typeof SettingsData.set === "function"`, `SettingsData.isManaged?.()`) does not count: the plugin does without it.
- Shell widgets a worker does not have, such as `DPopout` and the cards of the dash's own overview.

`Common/PluginApi.js` is the list, generated from the shell's sources by `scripts/gen-plugin-runtime.mjs`. Adding a stand-in to `PluginRuntime/` and running the script moves the plugins that needed it into workers.

To see which plugins are in a worker now:

```
$ dms ipc call plugins sandboxed
calculator [running] pid=48213 access=network
dockerManager [idle] pid=- access=use:containers
```

Plugins that share a worker have the same `pid`, the Bubblewrap process that everything in that sandbox runs under. A worker that nothing on screen needs is `idle`: it has no process.

## What differs in a worker

- The stand-ins hold what the shell tells them. `SettingsData` and `SessionData` are read only, apart from the plugin's own settings. Services are followed only if the plugin's code mentions them.
- A command runs in the worker's sandbox, or the shell runs it and carries its output, input and signals. See [Commands](#commands).
- The shell draws the pill from `pillIcon` and `pillText` itself, and handles clicks on a pill; they reach `pillClickAction` and the others. Popouts, panels, detail pages, desktop widgets, dash tabs and settings pages are drawn by the plugin and get the pointer and the keyboard.
- `parentScreen`, `barConfig` and `axis` are plain data, and `pillAnchor()` returns nothing.
- Launcher items cross to the shell as plain data, 200 at most. Without `process`, the shell takes of an item what the launcher shows: `id`, `name`, `comment`, `icon`, `iconType`, `keywords`, `imageUrl`, `imagePath`, `attribution`, `animated`. A picture has to be one the plugin could get itself: an ordinary file of the plugin's or in a folder you allowed it, also once links are followed, or an https address if it has `network`, which the shell's daemon fetches the way it makes the plugin's own requests and hands the launcher as a file. A live section's `sectionCard` and `expandable` do not cross: its items show as the launcher's ordinary rows. What choosing an item does is the plugin's `executeItem`; the launcher's own actions are not a plugin's to name.
- A plugin's translations are not shown to its worker if they are symbolic links.
- Without `process`, a plugin keeps at most 512 values and 512 KiB of settings, and 4 MiB of state.
- A desktop widget's own settings page is drawn by its worker like any other, and what it saves holds for every instance of the widget. Where a widget is shown (on the overlay, in the overview, click-through, on which screens) is set in the shell's part of that page and not by the plugin.
- An `IpcHandler` function is called without waiting for it, so `dms ipc call` prints nothing for it. Its `target` cannot be one of the shell's own, or one another worker has.
- A dash tab cannot be rearranged in the dash's edit mode.
- A menu opens within its window, and a worker's window is its content. Popouts and settings pages have room below them for a menu; panels whose size the shell decides do not.
- Players, windows, workspaces and audio nodes are objects that stay the same while the thing is there, filled in by the shell. What you set on one or call on it is asked of the shell: playback and output volume are done, windows (`activate()`, `close()`, `minimized`, `Hyprland.dispatch()`) need the `compositor` permission, and the volume of an input or of a program that records needs `microphone`. `AudioService.sink` and `source` are data; change them with the service's functions.
- A player's `position` is counted in the worker and corrected by the shell every ten seconds. Its `metadata` has the track id, the cover and a web address, and not the path of a file. Quitting and raising a player are not there.
- A tooltip (`DTooltip`) is drawn inside the plugin's window, and not at all where there is no room for it, as in a bar pill.
- `PopoutService.controlCenterPopout`, `dankDashPopout`, `batteryPopout` and `processListPopout` say whether the popout is open and can open and close it; the popout's content is not there.
- `SettingsData.barConfigs` has where each bar is and how it looks, and of the widgets on it only the plugin's own. `getPopupTriggerPosition()` answers with where the widget was last clicked.
- `DPopout` and `PluginPopout` are windows of the worker's own, which need the `windows` permission, and open and close without the shell's animation.
- Night mode, the VPN, the power menu, the trash, the island and the plugin's own desktop widgets and dash cards can be changed through their services. What `use:power`, `use:networks` and the like name is asked for as it is for a command.
- A `startupCheck` runs in the worker, before anything else of the plugin. `dms ipc call plugins enable` and `reload` do not wait for the worker: they print `PLUGIN_ENABLE_PENDING` or `PLUGIN_RELOAD_PENDING`, and `dms ipc call plugins status` says how it went.
- `PluginService` and `SettingsData` know the plugins of the worker and no others.
- A `FileView` on a path under your home directory reads the worker's home, unless the path is in a folder the plugin was allowed.

## Confined plugins

A manifest can list what the plugin needs more exactly than permissions do: these commands, these hosts, this folder. The shell then holds the plugin to that list instead of to its permissions. This is how a plugin that runs commands gets out of full access. You are asked about the list when you enable the plugin, and again if an update changes it; the plugin's page in Settings shows it.

```json
"grants": [
    { "kind": "exec", "id": "volume", "argv": ["wpctl", "set-volume", "@DEFAULT_SINK@", "{level:int}%"], "reason": "Change the volume" },
    { "kind": "clipboard", "mode": "write" },
    { "kind": "network", "hosts": ["api.example.com", "*.cdn.example.com"] },
    { "kind": "fs", "path": "~/Pictures/Screenshots", "mode": "read" },
    { "kind": "dbus", "bus": "session", "name": "org.kde.kdeconnect.*" },
    { "kind": "state", "names": ["battery", "weather"] }
]
```

An empty list is a plugin that needs nothing. A plugin that lists grants cannot provide lyrics or the weather: its command would run outside of any list. A confined plugin never runs inside the shell: where it cannot run in a worker, it does not load. [SandboxedExample](SandboxedExample) is one.

| grant | what it allows |
| --- | --- |
| `exec` | A command line on the host, with typed placeholders: `string`, `int`, `number`, `path`. A `Process` or `execDetached` of the plugin runs if its command line fits a grant, and what runs is rebuilt from the grant. `env` names the variables the plugin may set. `timeout` in ms. |
| `clipboard` | `write` to copy text, `read` to read it. Covers `dms cl copy`, `wl-copy`, `dms cl paste` and `wl-paste` as command lines. |
| `network` | Https on port 443 to the listed names at public addresses, for `XMLHttpRequest` and image sources. `*.example.com` covers the names under it, `*` every public host. |
| `fs` | Reading, or reading and writing, one directory. Never the home directory as a whole, the shell's own directories, other plugins, `~/.ssh` or `~/.gnupg`, nor a directory in another one the plugin may write. |
| `dbus` | Calls, properties and signals of one service through `DMSService.dbus*`. `org.example.*` covers the names under it. |
| `state` | What the shell's services know: `audio`, `battery`, `compositor`, `display`, `media`, `network`, `notifications`, `session`, `system`, `wallpaper`, `weather`. `compositor` is seeing the windows, not controlling them. `apps` is not something it sees: it may start your applications, and the dialog says so. |

A grant on a shell, an interpreter, `curl`, `xdg-open`, a program that reads the file it is given (`cat`, `jq`, `grep`) or the like, on a program the shell knows with arguments that make it do more (`date -f`, `pactl load-module`), on a program outside the system directories, or on systemd, NetworkManager, the secret service or the portals over D-Bus is full access, and the plugin's page says so. A command line no grant fits does not run, and the page lists what was refused.

A confined plugin sees the settings about looks and formatting only, and its `Paths` are its own data directory. `PluginHost.exec(id, args, callback)`, `PluginHost.copy()` and `PluginHost.fetch()` name grants directly.

## Settings as data

`settings` in a manifest is a QML file, as always, or a list of rows that the shell draws and stores itself:

| type | value | extra fields |
| --- | --- | --- |
| `toggle` | boolean | |
| `string` | text | `placeholder` |
| `choice` | one of `choices[].value` | `choices: [{ "value", "text" }]` |
| `number` | number | `min`, `max`, `step`, `unit` |
| `color` | `#rrggbb` or `#aarrggbb` | |
| `file`, `folder` | path | |

Every row takes `key`, `text`, `description` and `def`. `showWhen: { "key": "other", "equals": true }` shows the row only while another setting has that value. Every declared key has a value: `pluginData.<key>` is the stored value or `def`.

## What a worker is

The worker is `dms` itself, started through Bubblewrap in a systemd scope where the user's systemd is running, with a memory limit (2 GiB for a worker plugins share, 512 MiB for a plugin's own) and 256 tasks. It draws into a private Wayland server inside the shell, on the GPU the shell uses, and the shell samples its buffers. dux-qt-runtime's README has the details.

An idle plugin uses no CPU. Workers cost memory that plugins inside the shell do not: one QML engine and one renderer per worker, whatever the number of plugins in it. A plugin with a permission for one thing, or for the network, has a worker of its own; the rest share. On a Radeon 890M a worker takes about 56 MiB, and the shell itself is the same size as with those plugins inside of it. On a system without a GPU a worker draws with OpenGL on the CPU and takes several times that.
