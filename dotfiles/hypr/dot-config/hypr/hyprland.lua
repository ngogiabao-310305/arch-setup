-- =============================================================================
-- Wiki: https://wiki.hypr.land/configuring/
--
--
-- =============================================================================

-- Resolve per-user DMS files even when the main config is a shared symlink.
package.path = os.getenv("HOME") .. "/.config/hypr/?.lua;" .. package.path

local function load(mod)
    local ok, e = pcall(require, mod)
    if not ok then
        local msg = "[config] Error in " .. mod .. ".lua: " .. tostring(e)
        print(msg)
        pcall(hl.notification.create, { text = msg, duration = 20000, color = "rgb(ff5555)" })
    end
end

hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd --all")
    if not os.getenv("HYPRLAND_NO_SD_TARGET") then
        hl.exec_cmd("systemctl --user start hyprland-session.target")
    end
end)

hl.config({
    input = {
        kb_layout = "us",
        kb_options = "caps:instant", -- Toggle Caps Lock on key press.
        numlock_by_default = true,
        follow_mouse = 1,
        touchpad = {
            tap_to_click = true,
            natural_scroll = true,
            disable_while_typing = true,
        },
    },
    general = {
        gaps_in = 5,
        gaps_out = 10,
        border_size = 2,
        layout = "dwindle",
        resize_on_border = true,
        extend_border_grab_area = 4,
    },
    decoration = {
        rounding = 12,
        shadow = {
            enabled = true,
            range = 30,
            render_power = 4,
            offset = "0 5",
            color = "rgba(00000070)",
        },
    },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        focus_on_activate = true,
    },
    dwindle = {
        preserve_split = true,
    },
})

load("dms.colors")
load("dms.outputs")
load("dms.layout")
load("dms.animations")
load("dms.cursor")
load("dms.input")
require("dms.binds")

load("user.env")
load("user.autostart")
load("user.look")
load("user.rules")
load("user.binds")

require("dms.binds-user")
load("dms.windowrules")
