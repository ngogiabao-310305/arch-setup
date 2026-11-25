-- =============================================================================
-- user/rules.lua — Quy tắc cửa sổ cho từng app
-- Xem tên "class" của app đang mở bằng lệnh: hyprctl clients
-- =============================================================================

-- Cửa sổ nhỏ nên nổi (floating) thay vì chia ô
local floating = {
    "^(pavucontrol)$",
    "^(org\\.pulseaudio\\.pavucontrol)$",
    "^(blueman-manager)$",
    "^(nm-connection-editor)$",
    "^(org\\.kde\\.ark)$",
    "^(com\\.gabm\\.satty)$",
    "^(org\\.fcitx\\..*)$",
    "^(fcitx5-config-qt)$",
    "^(xdg-desktop-portal-gtk)$",
    "^(org\\.kde\\.kdeconnect.*)$",
    "^(com\\.github\\.jeromerobert\\.pdfarranger)$",
}
for i, class in ipairs(floating) do
    hl.window_rule({ name = "float-" .. i, match = { class = class }, float = true, center = true })
end

-- Picture-in-Picture của Brave: nổi + ghim trên mọi workspace
hl.window_rule({
    name  = "pip",
    match = { title = "^(Picture.in.[Pp]icture)$" },
    float = true,
    pin   = true,
})

-- Hộp thoại mở/lưu file luôn nổi giữa màn hình
hl.window_rule({
    name  = "file-dialogs",
    match = { title = "^(Open File|Save File|Open Folder|Save As|Mở tệp|Lưu tệp).*" },
    float = true,
    center = true,
})

-- Tor Browser: giữ kích thước mặc định (chống fingerprinting) → để nổi
hl.window_rule({ name = "tor", match = { class = "^(Tor Browser)$" }, float = true })
