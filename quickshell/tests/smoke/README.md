# Smoke checklist

`checklist.json` holds the regression rows, one per behavior a user would notice. `surfaces.json` lists every surface the standard checks run on: it takes keyboard input when first opened, Esc closes it, a click outside closes it. The runner lives in the dux-qa repo: it starts a scratch shell on niri, Hyprland and mango, headless, sends real key and pointer input through the compositor, and asks the shell what happened. `dux-qa.json` tells it how to start this shell, read its marks and seed its settings.

```sh
make smoke
make smoke SMOKE_ARGS="--compositor niri --row launcher-esc"
make smoke SMOKE_ARGS="--gpu nvidia"
make smoke SMOKE_ARGS="--list"
make smoke SMOKE_ARGS="--only surfaces --surface mux"
make smoke SMOKE_ARGS="--only rows"
make smoke SMOKE_ARGS="--row vpn.esc"
DUX_QA_BIN=/tmp/build/dms DUX_QA_RUNTIME=/path/to/dux-qt-runtime/build/src make smoke
```

It needs the dux-qa checkout at `~/projects/dux-qa` (or `DUX_QA=<path>`), mango, `dbus-run-session` and the `dms` on your `PATH`. It runs every compositor you have installed; nobody is expected to install a second one. Nothing opens in your session. See the dux-qa README for flags, GPU choice, the row format and how the session is isolated.

## Marks

A row names items by mark, never by file, tree position, geometry or color. Every surface base marks itself under its layer namespace (`DModal`, `DModalHost`, `DLauncherV2ModalHost`, `DPopoutHost`, `DSlideout`) or its `objectName` (`DFloatingWindow`), so a surface built on them needs no mark of its own. Other items register one line:

```qml
Component.onCompleted: Smoke.mark("launcher.search", root)
```

`Common/Smoke.qml` keeps the marks and answers `dms ipc call smoke read <mark>`. It does nothing unless the shell is started with `DMS_SMOKE=1`, which only the runner sets, and it never returns the text of a masked field. `focused` means the compositor gave the surface the keyboard and the item holds focus in it.

## Surface list

One line per surface, no test code; the dux-qa README has the format:

```json
{"id": "mux", "mark": "dms:mux", "open": "mux open"}
```

A surface whose check fails for a confirmed reason carries a `known` note for that check, so the run stays green and the note fails the run once the check passes. Only with evidence: what was done, what the marks reported, the code path.

Not covered yet: surfaces that no IPC call opens in the default scratch setup (context menus, dock menus, OSDs, tray menus, Wi-Fi, Bluetooth and polkit prompts), ones that need data a scratch session lacks (system update, config profiles, sessions), and one-off overlays with no base to mark (annotate, lock demo, bar and desktop widget editors, the Hyprland overview).

## Adding a row

- A row comes with the commit that fixes a regression a user hit, one row per fix. A new surface gets the standard set: first open takes input, Esc closes, outside click closes.
- Prove it: the row must fail with the fix reverted and pass with it. Say so in the commit.
- A row that cannot fail, or that flakes, is deleted.
- No new step types for one row. No sleeps: a step waits on state the shell reports, never on time.
