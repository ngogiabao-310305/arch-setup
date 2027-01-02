-- =============================================================================
--
-- =============================================================================

local scripts = os.getenv("HOME") .. "/.config/hypr/scripts/"

local function rebind(key, action, opts)
    pcall(hl.unbind, key)
    hl.bind(key, action, opts)
end

rebind("SUPER + space", hl.dsp.exec_cmd(scripts .. "toggle-input"), { description = "Switch between Bamboo and US English" })
rebind("SUPER + E", hl.dsp.exec_cmd("dolphin"))
rebind("SUPER + B", hl.dsp.exec_cmd("brave"))
rebind("SUPER + C", hl.dsp.exec_cmd("code"))                      -- VS Code
rebind("SUPER + I", hl.dsp.exec_cmd("dms ipc call settings focusOrToggle"))
rebind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd("dms ipc call processlist focusOrToggle"))

rebind("ALT + F4", hl.dsp.window.close())
rebind("SUPER + L", hl.dsp.exec_cmd("dms ipc call lock lock"))
rebind("SUPER + Slash", hl.dsp.exec_cmd("dms ipc call keybinds toggle hyprland"))

rebind("ALT + Tab", function()
    hl.dispatch(hl.dsp.window.cycle_next({ next = true }))
    hl.dispatch(hl.dsp.window.bring_to_top())
end)
rebind("ALT + SHIFT + Tab", function()
    hl.dispatch(hl.dsp.window.cycle_next({ next = false }))
    hl.dispatch(hl.dsp.window.bring_to_top())
end)

rebind("SUPER + ALT + W", hl.dsp.exec_cmd("dms ipc call workspace-rename open"))

rebind("Print", hl.dsp.exec_cmd("dms screenshot full"), { description = "Capture the full screen" })
rebind("SUPER + SHIFT + S", hl.dsp.exec_cmd("python3 " .. scripts .. "capture-menu.py"), { description = "Capture and record the screen" })
rebind("CTRL + SHIFT + Print", hl.dsp.exec_cmd(scripts .. "screenshot-annotate.sh full"))

rebind("SUPER + ALT + R", hl.dsp.exec_cmd(scripts .. "record.sh toggle"))
rebind("SUPER + ALT + P", hl.dsp.exec_cmd(scripts .. "record.sh replay"))
rebind("SUPER + ALT + S", hl.dsp.exec_cmd(scripts .. "record.sh save"))

rebind("XF86WebCam",      hl.dsp.exec_cmd(scripts .. "camera-toggle.sh"), { locked = true })
rebind("SUPER + ALT + C", hl.dsp.exec_cmd(scripts .. "camera-toggle.sh"))
rebind("XF86TouchpadToggle", hl.dsp.exec_cmd(scripts .. "touchpad-toggle.sh"), { locked = true })
rebind("XF86Calculator", hl.dsp.exec_cmd("dms ipc call spotlight toggle"))

rebind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("dms ipc call audio increment 1"), { locked = true, repeating = true })
rebind("XF86AudioLowerVolume", hl.dsp.exec_cmd("dms ipc call audio decrement 1"), { locked = true, repeating = true })

-- Use ordinary workspace switching when the wheel plugin is unavailable.
rebind("SUPER + mouse_down", hl.dsp.focus({ workspace = "r+1" }))
rebind("SUPER + mouse_up", hl.dsp.focus({ workspace = "r-1" }))
hl.unbind("SUPER + CTRL + mouse_down")
hl.unbind("SUPER + CTRL + mouse_up")

rebind("SUPER + 0", hl.dsp.focus({ workspace = "10" }))
for number = 1, 10 do
    local key = tostring(number % 10)
    rebind("SUPER + ALT + " .. key, hl.dsp.focus({ workspace = tostring(number + 10) }))
end
rebind("SUPER + ALT + G", hl.dsp.exec_cmd("~/.local/bin/hypr-go-to-workspace"), { description = "Go to a workspace by number" })

hl.bind("SUPER + ALT + H", function()
    local window = hl.get_active_window()
    if not window or not window.workspace or not window.monitor then return end
    local target = "special"
    if window.workspace.name == "special:special" then
        target = window.monitor.active_workspace.addressable_name
    elseif window.workspace.special then
        return
    end
    hl.dispatch(hl.dsp.window.move({ window = "address:" .. window.address, workspace = target, follow = false }))
end)

hl.bind("SUPER + Escape", function()
    local monitor = hl.get_active_monitor()
    if not monitor then return end
    local special = monitor.active_special_workspace
    if special then
        local name = special.name:gsub("^special:", "")
        hl.dispatch(hl.dsp.workspace.toggle_special(name))
    end
    local workspace = monitor.active_workspace
    if workspace and not workspace.is_empty then
        hl.dispatch(hl.dsp.focus({ workspace = "emptym" }))
    end
end, { description = "Show the desktop" })

-- Only windows explicitly floated with this shortcut get modifier-free drags.
local drag_plugin = os.getenv("HOME") .. "/.local/lib/hypr-window-controls/float-drag.so"
local drag_file = io.open(drag_plugin, "rb")
if drag_file then
    drag_file:close()
    pcall(hl.plugin.load, drag_plugin)
end
local function toggle_float_drag()
    hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
    if hl.plugin.float_drag and hl.plugin.float_drag.enable then
        hl.plugin.float_drag.enable()
    end
end
rebind("SUPER + SHIFT + T", toggle_float_drag, { description = "Toggle floating mode with left-drag to move and right-drag to resize" })
