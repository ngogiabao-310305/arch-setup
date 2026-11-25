-- =============================================================================
-- user/look.lua — Giao diện: blur, bóng, độ trong suốt
-- Màu viền, bo góc, khoảng cách cửa sổ: chỉnh trong DMS Settings (Super + ,)
-- =============================================================================
hl.config({
    decoration = {
        active_opacity   = 1.0,
        inactive_opacity = 0.94,     -- cửa sổ không focus hơi mờ → dễ nhìn cửa sổ đang dùng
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

-- Blur phía sau thanh bar, launcher, thông báo của DMS
hl.layer_rule({ match = { namespace = "^dms:.*" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "^(quickshell)$" }, blur = true, ignore_alpha = 0.3 })

-- Cử chỉ touchpad: vuốt 3 ngón ngang để chuyển workspace
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
