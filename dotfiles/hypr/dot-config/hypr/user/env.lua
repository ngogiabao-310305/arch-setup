-- =============================================================================
-- user/env.lua — Biến môi trường cho phiên Hyprland
-- =============================================================================

-- Bộ gõ tiếng Việt (fcitx5 + Bamboo)
-- GTK trên Wayland dùng giao thức text-input riêng, nên KHÔNG đặt GTK_IM_MODULE
-- (đã cấu hình gtk-im-module trong ~/.config/gtk-3.0 và gtk-4.0).
hl.env("QT_IM_MODULE", "fcitx")      -- app Qt cũ / XWayland (WPS cần biến này)
hl.env("XMODIFIERS", "@im=fcitx")    -- app X11 / XWayland
hl.env("SDL_IM_MODULE", "fcitx")

-- Qt: chạy native Wayland, theme theo qt6ct (DMS tự sinh màu)
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")

-- Electron (VS Code, Obsidian, Postman...) tự chọn Wayland
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-- Con trỏ chuột
hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-- Ứng dụng mặc định
hl.env("TERMINAL", "ghostty")
hl.env("BROWSER", "brave")
