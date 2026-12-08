-- =============================================================================
-- =============================================================================
hl.on("hyprland.start", function()
    hl.exec_cmd("fcitx5 -d --replace")
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    hl.exec_cmd([[
        plugin="$HOME/.local/lib/hypr-workspace-wheel/workspace-wheel.so"
        if [ -r "$plugin" ]; then
            hyprctl plugin load "$plugin"
        fi
    ]])
end)
