-- User overrides (khong bi ghi de khi update dots)

-- Chuột/trackpad nhạy hơn một chút (mặc định 0; tăng dần 0.1 -> 0.2 nếu cần)
-- scroll_factor CHỈ áp cho chuột (trackpad có input:touchpad:scroll_factor riêng).
-- Mặc định 1.0 = 120px mỗi nấc lăn. 1.5 = 180px, 2.0 = 240px.
hl.config({
    input = {
        sensitivity = 0.2,
        scroll_factor = 1.5
    }
})

-- Lưu ý: KHÔNG đặt emulate_discrete_scroll = 0.
-- Tùy chọn đó chỉ ảnh hưởng bánh xe chuột (không đụng trackpad) và làm chuột
-- có con lăn độ phân giải cao cuộn rất chậm. Cứ để mặc định = 1.
-- Cuộn mượt cho trackpad do plugin hypr-kinetic-scroll đảm nhiệm.

-- Chuot/Pad co high-resolution scroll: 1 nac lan co the ban ra nhieu event lien tiep
-- -> SUPER + lan chuot nhay 2-3 workspace. Delay nay gop cac event do lai.
hl.config({
    binds = {
        scroll_event_delay = 150
    }
})

-- Hyprland 0.57: auto-HDR khi fullscreen lam man hinh eDP-1 bi den
-- (moi lan F11/fullscreen video deu switch mode HDR -> den)
hl.config({
    render = {
        cm_auto_hdr = 0,
        -- 4K + iGPU: scheduler moi giup do rot frame khi fullscreen/chuyen workspace
        new_render_scheduling = true
    }
})

-- Vuốt ngang qua workspace cuối cùng: KHÔNG tạo workspace mới ngay giữa gesture.
-- Tạo workspace lúc đang vuốt làm compositor khựng đúng một nhịp.
hl.config({
    gestures = {
        workspace_swipe_create_new = false
    }
})

-- Chi bo khoang ho 50px giua 2 workspace khi truot (gay vach toi = giat).
-- Giu nguyen curve/toc do hieu ung chuyen workspace.
hl.config({
    general = {
        gaps_workspaces = 0
    }
})

-- Giữ sẵn workspace 4 rỗng làm "desktop" để vuốt ra ngoài vẫn có chỗ đáp
-- mà không phải tạo workspace giữa lúc vuốt.
hl.workspace_rule({ workspace = "4", persistent = true })

-- Giữ sẵn các desktop trống 6..10. Không có rule này, Hyprland HỦY workspace
-- trống khi rời đi rồi TẠO LẠI lúc vuốt tới -> nháy đen đúng 1 khung hình.
for i = 6, 10 do
    hl.workspace_rule({ workspace = tostring(i), persistent = true })
end

-- Hiệu ứng animation kiểu JaKooLit (preset 00-default.conf / UserAnimations.conf)
-- Curves
hl.curve("wind",      { type = "bezier", points = {{0.05, 0.9}, {0.1, 1.05}} })
hl.curve("winIn",     { type = "bezier", points = {{0.1, 1.1}, {0.1, 1.1}} })
hl.curve("winOut",    { type = "bezier", points = {{0.3, -0.3}, {0, 1}} })
hl.curve("liner",     { type = "bezier", points = {{1, 1}, {1, 1}} })
hl.curve("overshot",  { type = "bezier", points = {{0.05, 0.9}, {0.1, 1.05}} })
hl.curve("smoothOut", { type = "bezier", points = {{0.5, 0}, {0.99, 0.99}} })
hl.curve("smoothIn",  { type = "bezier", points = {{0.5, -0.5}, {0.68, 1.5}} })

-- Windows
hl.animation({ leaf = "windows",     enabled = true, speed = 6, bezier = "wind",      style = "slide" })
hl.animation({ leaf = "windowsIn",   enabled = true, speed = 5, bezier = "winIn",     style = "slide" })
-- Dong app kieu JaKooLit (00-default.conf): truot + mo dan, smoothOut
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 4, bezier = "smoothOut", style = "slide" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 5, bezier = "wind",      style = "slide" })

-- Border
hl.animation({ leaf = "border",      enabled = true, speed = 1,   bezier = "liner" })
-- hl.animation({ leaf = "borderangle", enabled = true, speed = 100, bezier = "liner", style = "loop" })  -- TAT: loop 60fps lam GPU luon thuc, gay lag khi vuot workspace

-- Fade (gồm cả In/Out để ghi đè giá trị end-4 cũ)
hl.animation({ leaf = "fade",    enabled = true, speed = 3, bezier = "smoothOut" })
hl.animation({ leaf = "fadeIn",  enabled = true, speed = 3, bezier = "smoothOut" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 4, bezier = "smoothOut" })

-- Workspaces
-- Chuyen workspace = 2 workspace truot canh nhau (workspace cu chay ra, workspace
-- moi chay vao). Hyprland tinh 2 nua nay bang 2 leaf RIENG: workspacesOut va
-- workspacesIn. Truoc day 2 leaf dung 2 curve khac nhau:
--   * workspacesIn  = winIn  (0.1,1.1)(0.1,1.1) -> vuot qua dich 10% roi bat nguoc lai
--   * workspacesOut = winOut (0.3,-0.3)(0,1)    -> di LUI mot doan roi moi chay
-- Hai curve lech nhau lam 2 workspace khong con cach nhau dung 1 man hinh:
-- chung chong len nhau / ho ra roi dap vao -> nhin ra dung mot cu "khung/giat".
-- => Dung CHUNG mot curve cho ca 3 leaf, khong overshoot, khong di lui.
--    y cua control point <= 1 => chi chay toi dich roi dung, khong bat nguoc.
-- speed = thoi luong: Hyprland tinh duration = speed * 100ms (hyprutils
-- AnimatedVariable: progress = elapsed_ms/100 / speed) -> 3 = 300ms.
hl.curve("wsSlide", { type = "bezier", points = {{0.2, 0.9}, {0.1, 1}} })
hl.animation({ leaf = "workspaces",    enabled = true, speed = 3, bezier = "wsSlide", style = "slide" })
hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 3, bezier = "wsSlide", style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 3, bezier = "wsSlide", style = "slide" })
-- Tat crossfade khi chuyen workspace: khong con hinh bong mo (2 workspace chong nhau)
hl.animation({ leaf = "fadeSwitch", enabled = false })
