hl.bind("CTRL+SUPER+ALT+Slash", hl.dsp.exec_cmd("xdg-open ~/.config/hypr/custom/keybinds.lua"), {description = "Edit user keybinds"} )
hl.bind("SUPER + escape", hl.dsp.global("quickshell:settingsToggle"), {description = "Toggle settings"})

-- An / hien Dynamic Island (SUPER + I)
pcall(hl.unbind, "SUPER + I")
pcall(hl.unbind, "SUPER + i")
hl.bind("SUPER + I", hl.dsp.global("quickshell:islandToggle"), { description = "Shell: Toggle dynamic island" })

-- Tiết kiệm pin: đảo tay (tắt/bật blur + hạ profile CPU). Tự động theo sạc
-- do service power-eco.service lo; phím này để ép tay khi cần.
hl.bind("SUPER + ALT + B",
    hl.dsp.exec_cmd("$HOME/.config/hypr/custom/scripts/power-eco.sh --toggle"),
    { description = "Power: Toggle eco mode" })

-- Tăng/giảm kích thước cửa sổ đang focus.
-- Floating: +/- 60px mỗi chiều. Tiled: chỉnh splitratio 0.05 (tự đảo dấu
-- tùy cửa sổ nằm ở nửa nào của split). Giữ phím để chạy liên tục.
hl.bind("SUPER + CTRL + Up",
    hl.dsp.exec_cmd("$HOME/.config/hypr/custom/scripts/resize-window.sh up"),
    { repeating = true, description = "Window: Resize bigger" })
hl.bind("SUPER + CTRL + Down",
    hl.dsp.exec_cmd("$HOME/.config/hypr/custom/scripts/resize-window.sh down"),
    { repeating = true, description = "Window: Resize smaller" })

-- Cửa sổ nổi kiểu kính (giống panel dashboard end-4): bo góc + mờ + xuyên thấu.
-- SUPER + ALT + G        : bật/tắt cho cửa sổ đang focus
-- SUPER + ALT + SHIFT + G: bật cho tất cả cửa sổ trên workspace hiện tại
hl.bind("SUPER + ALT + G",
    hl.dsp.exec_cmd("$HOME/.config/hypr/custom/scripts/glass-float.sh toggle"),
    { description = "Window: Glass float (toggle)" })
hl.bind("SUPER + ALT + SHIFT + G",
    hl.dsp.exec_cmd("$HOME/.config/hypr/custom/scripts/glass-float.sh all"),
    { description = "Window: Glass float all on workspace" })

-- Chuyển bộ gõ Anh <-> Việt. Bind ở tầng Hyprland thay vì phím tắt nội bộ
-- của fcitx5 để vẫn hoạt động khi game fullscreen đang giữ bàn phím.
hl.bind("SUPER + SPACE",
    hl.dsp.exec_cmd("$HOME/.config/hypr/custom/scripts/toggle-ime.sh"),
    { description = "Input: Toggle English/Vietnamese" })

-- ===== Chuyển qua lại giữa end-4 pc và MacShell =====
-- CTRL + SUPER + S: ghi trạng thái vào ~/.config/hypr/current-shell rồi
-- tắt shell cũ / bật shell mới. (end-4 mặc định dùng tổ hợp này cho scratchpad
-- nên phải bỏ bind cũ trước.)
pcall(hl.unbind, "CTRL + SUPER + S")
hl.bind("CTRL + SUPER + S",
    hl.dsp.exec_cmd("$HOME/.local/bin/switch-shell toggle"),
    { description = "Shell: Toggle end-4 / MacShell" })

-- Chỉ nạp module MacShell khi đang ở chế độ MacShell, để keybind của nó
-- không đè lên end-4 (và ngược lại).
local shell_state = io.open(HOME .. "/.config/hypr/current-shell", "r")
if shell_state then
    local active_shell = shell_state:read("*a"):gsub("%s+", "")
    shell_state:close()
    if active_shell == "macshell" then
        -- MacShell tự xử lý các phím này; bỏ bind của end-4 để tránh chạy 2 lần
        -- (SUPER_L/SUPER_R: end-4 dùng để mở fuzzel khi bấm riêng phím Super)
        for _, key in ipairs({ "SUPER + V", "SUPER + Period", "SUPER + L", "SUPER + SUPER_L", "SUPER + SUPER_R" }) do
            pcall(hl.unbind, key)
        end
        -- Ảnh chụp màn hình do MacShell lo (PrtSc = cả màn hình, Super+Shift+S = chọn vùng).
        -- Bỏ bind grim của end-4 trên đúng những phím đó: Hyprland coi "Print" và "PRINT"
        -- là hai bind riêng nên nếu không gỡ, PrtSc vừa chụp ngầm vào clipboard vừa mở MacShell.
        for _, key in ipairs({ "Print", "SUPER + SHIFT + S" }) do
            pcall(hl.unbind, key)
        end
        -- CTRL + Print: chỉ lưu file, và chỉ chạy MỘT lần (end-4 bind phím này hai lần:
        -- một lần lưu file + copy, một lần copy nữa, nên grim chạy 2 lần mỗi lần bấm).
        pcall(hl.unbind, "CTRL + Print")
        hl.bind("CTRL + Print", hl.dsp.exec_cmd(
            [==[mkdir -p "$(xdg-user-dir PICTURES)/Screenshots" && grim -o "$(hyprctl activeworkspace -j | jq -r '.monitor')" "$(xdg-user-dir PICTURES)/Screenshots/Screenshot_$(date '+%Y-%m-%d_%H.%M.%S').png"]==]
        ), { description = "Utilities: Screenshot >> file" })
        require("macshell")

        -- MacShell gốc bind Spotlight vào SUPER + Space, trùng với phím chuyển bộ gõ
        -- ở trên (bấm một lần là vừa đổi Anh/Việt vừa mở Spotlight). Giờ Spotlight
        -- nằm ở ALT + Space, còn ở đây bind lại phím IME sau cùng để chắc chắn nó
        -- thắng kể cả khi macshell.lua bị cài đè. Hyprland coi "Space" và "SPACE"
        -- là hai bind riêng nên phải gỡ cả hai.
        pcall(hl.unbind, "SUPER + Space")
        pcall(hl.unbind, "SUPER + SPACE")
        hl.bind("SUPER + SPACE",
            hl.dsp.exec_cmd("$HOME/.config/hypr/custom/scripts/toggle-ime.sh"),
            { description = "Input: Toggle English/Vietnamese" })
    end
end
