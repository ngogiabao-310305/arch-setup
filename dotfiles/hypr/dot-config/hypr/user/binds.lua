-- =============================================================================
-- user/binds.lua — Phím tắt KIỂU WINDOWS (ghi đè một số phím mặc định của DMS)
--
-- Xem toàn bộ phím tắt: Super + Shift + /   (hoặc Super + /)
-- Phím mặc định của DMS nằm ở dms/binds.lua (không sửa file đó).
-- =============================================================================

local scripts = os.getenv("HOME") .. "/.config/hypr/scripts/"

-- Gỡ phím cũ (nếu DMS đã gán) rồi gán lại
local function rebind(key, action, opts)
    pcall(hl.unbind, key)
    hl.bind(key, action, opts)
end

-- ---- Ứng dụng -----------------------------------------------------------------
rebind("SUPER + E", hl.dsp.exec_cmd("dolphin"))                   -- như File Explorer
rebind("SUPER + B", hl.dsp.exec_cmd("brave"))                     -- trình duyệt
rebind("SUPER + C", hl.dsp.exec_cmd("code"))                      -- VS Code
rebind("SUPER + I", hl.dsp.exec_cmd("dms ipc call settings focusOrToggle")) -- như Settings
rebind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd("dms ipc call processlist focusOrToggle")) -- như Task Manager

-- ---- Cửa sổ -------------------------------------------------------------------
rebind("ALT + F4", hl.dsp.window.close())
rebind("SUPER + L", hl.dsp.exec_cmd("dms ipc call lock lock"))   -- khóa màn hình như Windows
rebind("SUPER + Slash", hl.dsp.exec_cmd("dms ipc call keybinds toggle hyprland")) -- bảng phím tắt

-- Alt + Tab: chuyển qua lại giữa các cửa sổ
rebind("ALT + Tab", function()
    hl.dispatch(hl.dsp.window.cycle_next({ next = true }))
    hl.dispatch(hl.dsp.window.bring_to_top())
end)
rebind("ALT + SHIFT + Tab", function()
    hl.dispatch(hl.dsp.window.cycle_next({ next = false }))
    hl.dispatch(hl.dsp.window.bring_to_top())
end)

-- Đổi tên workspace (DMS gán ở Super+Alt+R, ta dời sang Super+Alt+W)
rebind("SUPER + ALT + W", hl.dsp.exec_cmd("dms ipc call workspace-rename open"))

-- ---- Chụp & quay màn hình -------------------------------------------------------
-- Print / Ctrl+Print / Alt+Print: chụp nhanh của DMS (vùng / toàn màn hình / cửa sổ)
-- Super + Shift + S: như Snipping Tool → chọn vùng, mở Satty để vẽ/chú thích
rebind("SUPER + SHIFT + S", hl.dsp.exec_cmd(scripts .. "screenshot-annotate.sh"))
rebind("SHIFT + Print",     hl.dsp.exec_cmd(scripts .. "screenshot-annotate.sh full"))

-- Quay màn hình bằng GPU Screen Recorder
rebind("SUPER + ALT + R", hl.dsp.exec_cmd(scripts .. "record.sh toggle"))   -- bắt đầu/dừng quay
rebind("SUPER + ALT + P", hl.dsp.exec_cmd(scripts .. "record.sh replay"))   -- bật/tắt chế độ replay
rebind("SUPER + ALT + S", hl.dsp.exec_cmd(scripts .. "record.sh save"))     -- lưu 60 giây vừa qua

-- ---- Phần cứng ------------------------------------------------------------------
-- Phím camera (tên phím khác nhau tùy hãng; xem tên bằng lệnh: wev)
rebind("XF86WebCam",      hl.dsp.exec_cmd(scripts .. "camera-toggle.sh"), { locked = true })
rebind("SUPER + ALT + C", hl.dsp.exec_cmd(scripts .. "camera-toggle.sh"))
rebind("XF86TouchpadToggle", hl.dsp.exec_cmd(scripts .. "touchpad-toggle.sh"), { locked = true })
rebind("XF86Calculator", hl.dsp.exec_cmd("dms ipc call spotlight toggle"))
