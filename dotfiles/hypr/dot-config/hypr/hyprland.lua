-- =============================================================================
-- hyprland.lua — File cấu hình chính của Hyprland (cú pháp Lua, Hyprland 0.55+)
-- Wiki: https://wiki.hypr.land/configuring/
--
-- Cấu hình chia thành nhiều file nhỏ để dễ sửa khi có lỗi:
--   dms/*.lua    → DO DMS QUẢN LÝ (màu, bố cục, animation, phím tắt gốc...).
--                  Chỉnh bằng giao diện Settings của DMS (Super + ,), KHÔNG sửa tay.
--   user/*.lua   → CỦA BẠN (nằm trong repo arch-setup, sửa thoải mái):
--       env.lua        biến môi trường (bộ gõ tiếng Việt, con trỏ...)
--       autostart.lua  chương trình tự chạy khi đăng nhập
--       look.lua       giao diện: blur, bóng, độ trong suốt
--       rules.lua      quy tắc cho từng app (nổi, workspace...)
--       binds.lua      phím tắt kiểu Windows (ghi đè phím của DMS)
--
-- Lưu file là Hyprland tự áp dụng. Có lỗi → thanh đỏ ở đầu màn hình,
-- hoặc chạy: hyprctl configerrors
-- =============================================================================

-- Nạp 1 module, nếu lỗi thì báo nhưng KHÔNG làm hỏng cả cấu hình
local function load(mod)
    local ok, e = pcall(require, mod)
    if not ok then
        local msg = "[config] Lỗi trong " .. mod .. ".lua: " .. tostring(e)
        print(msg)
        pcall(hl.notification.create, { text = msg, duration = 20000, color = "rgb(ff5555)" })
    end
end

-- ---- Khởi động phiên: báo cho systemd để DMS (dms.service) tự chạy -----------
hl.on("hyprland.start", function()
    hl.exec_cmd("dbus-update-activation-environment --systemd --all")
    if not os.getenv("HYPRLAND_NO_SD_TARGET") then
        hl.exec_cmd("systemctl --user start hyprland-session.target")
    end
end)

-- ---- Cấu hình nền (DMS có thể ghi đè một phần bên dưới) ----------------------
hl.config({
    input = {
        kb_layout = "us",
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

-- ---- Phần do DMS quản lý ----------------------------------------------------
load("dms.colors")
load("dms.outputs")
load("dms.layout")
load("dms.animations")
load("dms.cursor")
load("dms.input")
load("dms.binds")

-- ---- Phần của bạn -------------------------------------------------------------
load("user.env")
load("user.autostart")
load("user.look")
load("user.rules")
load("user.binds")

-- Phím tắt bạn chỉnh bằng giao diện DMS (nạp cuối để luôn được ưu tiên)
load("dms.binds-user")
load("dms.windowrules")
