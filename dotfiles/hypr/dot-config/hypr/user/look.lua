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

-- Let touchpad users lift and reposition a finger while selecting a screenshot.
-- Restore the original drag lock after the last output closes its selector.
local screenshotLayers = {}
local previousDragLock
hl.on("layer.opened", function(layer)
    if layer.namespace ~= "dms-screenshot" and layer.namespace ~= "dms:screenshot" then return end
    if not next(screenshotLayers) then
        previousDragLock = hl.get_config("input.touchpad.drag_lock")
        if previousDragLock == 0 or previousDragLock == false then
            hl.config({ input = { touchpad = { drag_lock = 1 } } })
        end
    end
    screenshotLayers[layer.address] = true
end)
hl.on("layer.closed", function(layer)
    if not screenshotLayers[layer.address] then return end
    screenshotLayers[layer.address] = nil
    if not next(screenshotLayers) then
        if previousDragLock == 0 or previousDragLock == false then
            hl.config({ input = { touchpad = { drag_lock = 0 } } })
        end
        previousDragLock = nil
    end
end)
