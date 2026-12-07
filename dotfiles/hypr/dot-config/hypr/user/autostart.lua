-- =============================================================================
-- =============================================================================
hl.on("hyprland.start", function()
    hl.exec_cmd("fcitx5 -d --replace")
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
end)
