---
name: computer-use
description: Operate and visually test native Linux GUI applications through shell tools and screenshots using an isolated Xvfb desktop. Use for desktop app interaction, visual debugging, and GUI workflow verification when dedicated computer-use tools are unavailable or unsuitable. Prefer browser automation for browser-only tasks.
---

# Computer use through a Linux virtual desktop

Combine shell execution, a virtual X11 display, input injection, and image inspection to operate a real application. This is an observe–act–verify workflow, not a claim that launching a process proves its GUI works.

## Choose the environment

Check for a shell tool and a tool that can actually display local screenshot images to the model (such as `view_image`). Check installed commands with `command -v`: `Xvfb`, `xdpyinfo`, `xdotool`, ImageMagick `import`, and a window manager such as `xfwm4` or `openbox`. An isolated D-Bus session is useful for desktop integration. Adapt to available equivalents; do not silently install packages or change desktop configuration.

Prefer a separate virtual display for app development and tests. Do not fall back to the user's active desktop just because virtual-display access fails. Xvfb isolates the display, **not** filesystem, network, audio output, or application side effects. Use temporary app data and fixtures where the task permits. Existing task authorization still governs any external actions performed through the GUI.

Xvfb exercises X11, not native Wayland. Unset `WAYLAND_DISPLAY` for the test process; if necessary select the application's X11 backend explicitly. Software OpenGL (`LIBGL_ALWAYS_SOFTWARE=1`) can help on headless systems but does not qualify GPU performance. A separate display does not mute sound.

Desktop file choosers may escape the virtual display through the user's existing
XDG desktop portal even when the application itself uses Xvfb. Prefer a direct
path or CLI argument when the dialog is not the behavior under test. Otherwise,
launch the application with an isolated runtime and private session bus, unset
`WAYLAND_DISPLAY`, select its X11 backend (for example
`QT_QPA_PLATFORM=xcb`), and disable opportunistic portal use where supported
(for example `GTK_USE_PORTAL=0`). Verify any dialog's display, window PID, and
session ownership before interacting with it; never operate a chooser that
appeared in the user's real desktop session. If portal behavior itself must be
tested, start the required portal and backend inside the same private D-Bus
session rather than connecting to the user's portal.

## Start a desktop and retain its identity

Create a unique temporary directory for logs, screenshots, and session state. Use Xvfb's `-displayfd` to allocate an available display rather than assuming `:99` is free. For example, in a shell whose process lifetime you retain:

```sh
test_root=$(mktemp -d /tmp/computer-use.XXXXXX)
Xvfb -displayfd 3 -screen 0 1440x1000x24 -nolisten tcp \
  3>"$test_root/display-number" >"$test_root/xvfb.log" 2>&1 &
xvfb_pid=$!
```

Wait briefly and with a deadline for a nonempty `display-number`; if Xvfb exits, inspect its log. Once ready:

```sh
test_display=":$(cat "$test_root/display-number")"
env DISPLAY="$test_display" xdpyinfo >"$test_root/display-info.txt"
```

Record the directory, display, process IDs, and tool process/session handles. Shell variables do not automatically persist between tool calls. Keep long-lived processes in supported persistent sessions, or ensure background jobs survive their launching shell. Track only the processes you start.

Start a window manager when testing normal window behavior, dialogs, focus, or plugin editors. A representative launch is:

```sh
env -u WAYLAND_DISPLAY DISPLAY="$test_display" \
  XDG_CONFIG_HOME="$test_root/config" XDG_CACHE_HOME="$test_root/cache" \
  dbus-run-session -- xfwm4 --compositor=off --sm-client-disable
```

Run this as a retained process, then launch the target application with the same explicit display. If the app requires shared session D-Bus services, launch the window manager and app inside the same private `dbus-run-session`; independently launched processes do not inherit its bus. File portals may need desktop services beyond a window manager. Changing XDG paths can also hide required user configuration, so scope those overrides deliberately. Never repurpose `HOME` or `CODEX_HOME` for test state.

An X-socket access error inside a sandbox can require the environment's normal command escalation. Diagnose permissions separately from application failure; do not disable sandboxing or X access control globally.

## Observe, act, verify

1. Launch the application and inspect startup logs. Wait for its window with a bounded timeout. Use `xdotool search --name` and `getwindowpid`/`getwindowgeometry` to identify the intended window; match title and PID when multiple instances exist.
2. Capture the virtual desktop:

   ```sh
   env DISPLAY="$test_display" import -window root "$test_root/before.png"
   ```

   Open the PNG with the image-viewing tool. Never infer the screen's contents from a successful screenshot command alone.
3. Activate the correct window, then perform a small action grounded in the latest screenshot. Examples, using coordinates measured from that screenshot:

   ```sh
   env DISPLAY="$test_display" xdotool windowactivate --sync "$window_id"
   env DISPLAY="$test_display" xdotool mousemove 420 300 click 1
   env DISPLAY="$test_display" xdotool key --clearmodifiers ctrl+z
   env DISPLAY="$test_display" xdotool type --clearmodifiers -- 'test phrase'
   ```

   For a drag, move to its start, press `mousedown 1`, move through intermediate coordinates, and finish with `mouseup 1`. Allow event processing between steps. For double-click, use a short delay between two clicks. Release held keys/buttons even if a test fails.
4. Wait briefly for the expected state, capture a new screenshot, and inspect it. Re-measure coordinates after resizing, scrolling, opening a modal, or revealing controls. Do not run a long sequence of blind coordinate clicks.
5. Verify the outcome at the appropriate level: visible state for layout/interaction, logs for failures, and saved artifacts for persistence/export. An audio playhead moving is not proof of audible or correct audio; inspect rendered samples or suitable audio evidence separately.

For regression coverage, use meaningful scenarios: make an edit, undo it, save/reopen it, export and inspect the artifact, or recover after a deliberately terminated **test instance**. Test unsaved-change prompts with disposable edits. Prefer the title-bar close button or the app's own exit action; a force-kill does not exercise graceful shutdown.

## Troubleshoot from evidence

- **Missing decorations, focus/resize failures, plugin `BadAtom` errors:** check the window manager and X11 desktop properties before blaming application logic. Bare Xvfb is only an X server.
- **Black/blank screenshots:** verify display, window mapping, logs, rendering backend, and startup readiness. Try software GL when appropriate.
- **Clicks miss:** inspect current geometry, scaling, decorations, scroll offsets, and modal state. `windowactivate` needs a cooperating window manager; coordinate input is generally more representative than sending synthetic events directly to a window.
- **A dialog never appears:** investigate session-bus/portal availability and whether the application launched another window. Do not count a cancelled or unavailable file dialog as a successful save test.
- **GUI crashes:** preserve the log and last screenshot, note the exact triggering action, and reproduce in the isolated instance. Stop repeating identical attempts when no new evidence is being obtained.
- **No image-viewing capability:** report that visual verification is unavailable. Shell/window-tree checks remain useful but are not visual inspection.

## Finish cleanly and report precisely

Close the test application gracefully when practical. Stop only the window manager, bus, and Xvfb processes you created, using retained handles or verified process identities; avoid broad `pkill` patterns and never delete arbitrary X socket/lock files. Retain useful screenshots/logs until the task's evidence is recorded, then remove disposable artifacts as appropriate.

Report the workflows actually exercised, their outcomes, and material limits. Distinguish a virtual X11/software-rendering test from the user's native Wayland/GPU environment, and scripted interaction from a full usability assessment. Include screenshot paths when they help a reviewer inspect the result.
