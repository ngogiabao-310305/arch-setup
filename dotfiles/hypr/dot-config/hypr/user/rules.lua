-- Let Hyprland handle normal windows, transients and fixed-size dialogs.
-- Keep these cross-application rules for picture-in-picture and file dialogs.
hl.window_rule({
    name  = "pip",
    match = { title = "^(Picture.in.[Pp]icture)$" },
    float = true,
    pin   = true,
})

hl.window_rule({
    name  = "file-dialogs",
    match = { title = "^(Open File|Save File|Open Folder|Save As|Mở tệp|Lưu tệp).*" },
    float = true,
    center = true,
})

-- Rebuild the window plugins when Hyprland's ABI changes.
local native_frame = os.getenv("HOME") .. "/.local/lib/hypr-window-controls/native-frame-current.so"
local native_frame_file = io.open(native_frame, "rb")
if native_frame_file then
    native_frame_file:close()
    hl.plugin.load(native_frame)

    -- The inline minimize button uses the native frame handler.
    local controls = os.getenv("HOME") .. "/.local/lib/hypr-window-controls/inline-controls.so"
    local controls_file = io.open(controls, "rb")
    if controls_file then
        controls_file:close()
        hl.plugin.load(controls)
    end
end

local window_zoom = os.getenv("HOME") .. "/.local/lib/hypr-window-controls/window-wheel-zoom.so"
local window_zoom_file = io.open(window_zoom, "rb")
if window_zoom_file then
    window_zoom_file:close()
    hl.plugin.load(window_zoom)
end
