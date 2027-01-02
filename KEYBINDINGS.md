# Arch Setup shortcuts for Hyprland and DMS

Press **Super + /** to see shortcuts on your desktop. **Super** is the Windows key and **PrtSc** is Print Screen. Shortcuts separated by “or” perform the same action.

[Applications](#applications) · [DMS](#dms) · [Windows](#windows) · [Layout](#layout) · [Workspaces](#workspaces) · [Displays](#displays) · [Screenshots and recording](#screenshots-and-recording) · [Hardware](#hardware) · [Ghostty](#ghostty)

This guide covers the 148 keyboard and mouse bindings registered by Hyprland on the reference machine, plus plugin shortcuts, touchpad gestures and custom Ghostty bindings. It excludes application-specific defaults.

## Applications

| Shortcut or gesture | Action |
|---|---|
| `Super + Ctrl` | Press and release both keys to open the app launcher. Requires the `workspace-wheel` plugin. |
| `Alt + Space` | Toggle the Spotlight bar. |
| `Super + T` or `Super + Enter` | Open the preferred terminal. |
| `Super + E` | Open the default file manager at your home folder. |
| `Super + B` | Open the default HTTPS browser. |
| `Super + C` | Open the preferred editor (defaults to the text/plain handler). |
| `Super + Space` | Switch between Bamboo Telex and US English across applications. The system remembers your choice at the next login. |
| `Ctrl + Shift + Esc` or `Ctrl + Alt + Delete` | Open or focus the process manager. |

The browser and file manager follow the desktop defaults for HTTPS and folders. To choose a separate editor for `Super + C`, put its desktop entry ID on one line in `~/.config/arch-setup/editor.desktop-id`. Removing the file restores the default text editor.

Terminal shortcuts and the Arch and Kali update windows use `xdg-terminal-exec`. List preferred terminal desktop IDs in `~/.config/xdg-terminals.list`, one per line in priority order. Older installations without the launcher can use native terminal entries with a compatible command flag.

## DMS

| Shortcut or gesture | Action |
|---|---|
| `Super + /` | Show the Hyprland shortcut list. |
| `Super + I` | Open or focus Settings. |
| `Super + A` | Open the control center. |
| `Super + D` | Open the DMS dashboard. |
| `Super + M` | Open media controls. |
| `Super + Y` | Open the wallpaper panel. |
| `Super + V` | Show clipboard history. |
| `Super + N` | Toggle the notepad. |
| `Super + Shift + N` | Expand or collapse the notepad. |
| `Super + Ctrl + N` | Toggle the notification panel. |
| `Super + Shift + C` | Open the color picker. |
| `Super + Alt + N` | Toggle night light. |
| `Super + Alt + I` | Toggle the idle inhibitor to keep the system awake while idle. |
| `Super + L` | Lock the session. |
| `Super + X` | Open the power menu. You can also use `Super + X` on the lock screen. |

## Windows

| Shortcut or gesture | Action |
|---|---|
| `Super + Tab` | Show the window and workspace overview. |
| `Alt + Tab` | Focus the next window and bring it to the front. |
| `Alt + Shift + Tab` | Focus the previous window and bring it to the front. |
| `Super + Q` or `Alt + F4` | Close the active window. |
| `Super + Home` | Focus the first window on the current workspace, ordered top to bottom and then left to right. |
| `Super + End` | Focus the last window on the current workspace, ordered top to bottom and then left to right. |
| `Super + ←` or `Super + H` | Focus the window to the left. |
| `Super + ↓` or `Super + J` | Focus the window below. |
| `Super + ↑` or `Super + K` | Focus the window above. |
| `Super + →` | Focus the window to the right. |
| `Super + Shift + ←` or `Super + Shift + H` | Move the window left. |
| `Super + Shift + ↓` or `Super + Shift + J` | Move the window down. |
| `Super + Shift + ↑` or `Super + Shift + K` | Move the window up. |
| `Super + Shift + →` or `Super + Shift + L` | Move the window right. |
| `Super + Alt + H` | Send the window to the scratchpad or bring it back to the current workspace. |
| `Super + S` | Show or hide the scratchpad. |
| `Super + Ctrl + S` | Move the selected window to the current workspace (`+0`). |
| `Super + Esc` | Hide any open special workspace. If the current workspace has windows, switch to an empty one on the same display. |

## Layout

| Shortcut or gesture | Action |
|---|---|
| `Super + F` | Maximize or restore the window. |
| `Super + Ctrl + F` | Maximize the window. Pressing again leaves it maximized. |
| `Super + Shift + F` | Toggle fullscreen mode. |
| `Super + Shift + T` | Float the active window and enable the mouse controls below. Press again to tile it and stop modifier-free dragging. |
| `Super + W` | Group or ungroup windows. |
| `Super + Shift + W` | Open the window rules editor. |
| `Super + R` | Switch between horizontal and vertical splits. |
| `Super + [` | Place the next split on the left. |
| `Super + ]` | Place the next split on the right. |
| `Super + -` | Decrease the width by 100 px. Hold to repeat. |
| `Super + =` | Increase the width by 100 px. Hold to repeat. |
| `Super + Shift + -` | Decrease the height by 100 px. Hold to repeat. |
| `Super + Shift + =` | Increase the height by 100 px. Hold to repeat. |
| `Left-drag` | Move the focused window after floating it with `Super + Shift + T`. Release all keys before dragging. |
| `Right-drag` | Resize that same floating window without holding Super. |
| `Super + left-drag` | Move a tiled or floating window. |
| `Super + right-drag` | Resize a tiled or floating window. |
| `Ctrl + Shift + scroll` | With `window-wheel-zoom`, scroll up to enlarge the tile under the pointer or down to shrink it. Release either key at or above halfway to maximize the window, or below halfway to restore its original size. |

### When to hold Super

Press **Super + Shift + T**, release the keys, then drag inside the focused window. A plain click or right-click still goes to the app. Dragging at least 5 px moves or resizes the window. Hold **Shift** before dragging to let the app handle the drag instead. The app may assign its own meaning to Shift.

Press **Super + Shift + T** again to return to tiling. Hold **Super** to move or resize tiled windows and dialogs that opened floating automatically. Exit fullscreen or maximized mode before using modifier-free dragging.

These controls require the `float-drag` plugin. If it is unavailable, use the Super shortcuts. After a Hyprland upgrade, run `bash scripts/build-float-drag.sh` from the repository and sign in again.

## Workspaces

| Shortcut or gesture | Action |
|---|---|
| `Super + 1–9` | Switch to workspace 1–9 using the corresponding number key. |
| `Super + 0` | Switch to workspace 10. |
| `Super + Alt + 1–9` | Switch to workspace 11–19 using the corresponding number key. |
| `Super + Alt + 0` | Switch to workspace 20. |
| `Super + Alt + G` | Enter a workspace number and press Enter to jump to it. Numbers above 20 also work. |
| `Super + Alt + W` | Rename the current workspace. |
| `Super + Page Up` | Switch to the previous existing workspace. |
| `Super + Page Down` or `Super + U` | Switch to the next existing workspace. |
| `Super + Shift + 1–9` | Move the window to workspace 1–9. |
| `Super + Shift + Page Up` or `Super + Shift + I` or `Super + Ctrl + ↑` or `Super + Ctrl + I` | Move the window to the previous existing workspace. |
| `Super + Shift + Page Down` or `Super + Shift + U` or `Super + Ctrl + ↓` or `Super + Ctrl + U` | Move the window to the next existing workspace. |
| `Super + scroll up` or `Super + scroll down` | Browse workspaces in either direction. With `workspace-wheel`, hold Super to preview and release it to select. |
| `Three-finger horizontal swipe` | Switch workspaces using the touchpad. |

Use `Super + 0` to switch to workspace 10. Only workspaces 1–9 have direct number shortcuts for moving windows.

## Displays

> **Multiple displays required for directional shortcuts.** These shortcuts move focus or a window between physical displays. If there is no active display in the chosen direction, the window stays where it is.
>
> For example, with an external monitor to the right of your laptop, press `Super + Ctrl + Shift + →` to move the active window to that monitor. Press `Super + Ctrl + Shift + ←` to bring it back.
>
> **Using one screen?** Press `Super + Shift + Page Up` or `Super + Shift + Page Down` to move the window between [workspaces](#workspaces) on that screen.

| Shortcut or gesture | Action |
|---|---|
| `Super + Ctrl + ←` or `Super + Ctrl + H` | Focus the display to the left. |
| `Super + Ctrl + J` | Focus the display below. |
| `Super + Ctrl + K` | Focus the display above. |
| `Super + Ctrl + →` or `Super + Ctrl + L` | Focus the display to the right. |
| `Super + Ctrl + Shift + ←` or `Super + Ctrl + Shift + H` | Move the window to the display on the left. |
| `Super + Ctrl + Shift + ↓` or `Super + Ctrl + Shift + J` | Move the window to the display below. |
| `Super + Ctrl + Shift + ↑` or `Super + Ctrl + Shift + K` | Move the window to the display above. |
| `Super + Ctrl + Shift + →` or `Super + Ctrl + Shift + L` | Move the window to the display on the right. |
| `Super + P` | Cycle through saved DMS display profiles. Requires manual profile selection and at least one saved profile. |
| `Super + Shift + P` | Turn the displays on or off using DPMS. |

## Screenshots and recording

| Shortcut or gesture | Action |
|---|---|
| `PrtSc` | Capture the entire focused display. |
| `Alt + PrtSc` | Capture the active window. |
| `Ctrl + Shift + PrtSc` | Capture the full screen and open the annotation editor. |
| `Super + Shift + S` | Drag to capture a region. To record, choose **Record screen**, select a region or **Full screen**, then press **Start**. |
| `Super + Alt + R` | Start or stop screen recording. |
| `Super + Alt + P` | Turn the replay buffer on or off. |
| `Super + Alt + S` | Save up to the last 60 seconds while the replay buffer is active. |

## Hardware

| Shortcut or gesture | Action |
|---|---|
| `XF86AudioRaiseVolume` | Raise the system volume by one step. |
| `XF86AudioLowerVolume` | Lower the system volume by one step. |
| `XF86AudioMute` | Mute or unmute the speakers. |
| `XF86AudioMicMute` | Mute or unmute the microphone. |
| `XF86AudioPlay` | Play or pause media. |
| `XF86AudioPause` | Pause or resume playback. |
| `XF86AudioPrev` | Skip to the previous track. |
| `XF86AudioNext` | Skip to the next track. |
| `XF86MonBrightnessUp` | Increase display brightness by five steps. |
| `XF86MonBrightnessDown` | Decrease display brightness by five steps. |
| `XF86WebCam` or `Super + Alt + C` | Enable or disable the camera. |
| `XF86TouchpadToggle` | Enable or disable the touchpad. |
| `XF86Calculator` | Open Spotlight. |
| `Ctrl + XF86AudioRaiseVolume` | Raise the media player volume by three steps. |
| `Ctrl + XF86AudioLowerVolume` | Lower the media player volume by three steps. |

The `XF86` names refer to the keys marked with hardware or media icons. On some keyboards, hold `Fn` to use them.

## Ghostty

| Shortcut or gesture | Action |
|---|---|
| `Ctrl + Shift + N` | Open a new window. |
| `Ctrl + Shift + T` | Open a new tab. |
| `Ctrl + Plus` | Increase the font size. |
| `Ctrl + Minus` | Decrease the font size. |
| `Ctrl + 0` | Reset the font size. |
| `Ctrl + C` | Copy selected text. If nothing is selected, Ghostty passes the keystroke to the terminal. |
| `Ctrl + V` | Paste from the clipboard. |

## Check your bindings

Run `hyprctl binds` to list the bindings Hyprland has loaded and `hyprctl plugin list` to see active plugins. Plugin shortcuts may be missing from the Hyprland list.

Hyprland loads the [DMS defaults](templates/hypr-dms/binds.lua) first, then the [system bindings](dotfiles/hypr/dot-config/hypr/user/binds.lua) and finally the per-user overrides in `~/.config/hypr/dms/binds-user.lua`. Ghostty uses its own [configuration file](dotfiles/ghostty/dot-config/ghostty/config).
