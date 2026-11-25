-- =============================================================================
-- user/autostart.lua — Chương trình tự chạy khi đăng nhập
-- (Thanh bar, thông báo, khóa màn hình, polkit... đã do DMS lo.)
-- =============================================================================
hl.on("hyprland.start", function()
    hl.exec_cmd("fcitx5 -d --replace")                 -- bộ gõ tiếng Việt
    hl.exec_cmd("kdeconnectd")                         -- kết nối điện thoại
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
end)
