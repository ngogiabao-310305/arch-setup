-- =============================================================================
-- =============================================================================
hl.config({
    decoration = {
        active_opacity   = 1.0,
        inactive_opacity = 0.94,
        blur = {
            enabled  = true,
            size     = 8,
            passes   = 3,
            vibrancy = 0.17,
            noise    = 0.02,
            popups   = true,
        },
        dim_inactive = false,
    },
})

hl.layer_rule({ match = { namespace = "^dms:.*" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "^(quickshell)$" }, blur = true, ignore_alpha = 0.3 })

-- hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

hl.monitor({ output = "eDP-1", mode = "preferred", position = "auto", scale = 4 / 3 })

-- Shared workspace release animation for touchpad and wheel.
hl.curve("workspace_smooth", { type = "bezier", points = { { 0.24, 0.58 }, { 0.35, 1.0 } } })
for _, leaf in ipairs({ "workspaces", "workspacesIn", "workspacesOut" }) do
    hl.animation({ leaf = leaf, enabled = true, speed = 3.2, bezier = "workspace_smooth", style = "slide" })
end

-- Keep numbered workspaces available even while empty.
for number = 1, 10 do
    hl.workspace_rule({ workspace = tostring(number), persistent = true })
end
