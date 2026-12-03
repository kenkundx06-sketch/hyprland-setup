-- Tự mở bố cục rice khi đăng nhập
hl.on("hyprland.start", function()
  -- Cuộn quán tính cho touchpad (plugin hypr-kinetic-scroll).
  -- Sau khi cập nhật Hyprland phải build lại:
  --   make -C ~/.local/share/hypr-plugins/hypr-kinetic-scroll
  -- Sau mỗi lần Hyprland cập nhật: build lại .so rồi đăng nhập lại. Chỉ cần
  -- build lại trong phiên đang chạy là KHÔNG đủ: chuỗi version của bản build cũ
  -- là symbol GNU_UNIQUE, glibc giữ lại trong tiến trình nên bản mới vẫn đọc
  -- nhầm version cũ và báo mismatch cho tới khi Hyprland khởi động lại.
  hl.exec_cmd("hyprctl plugin load $HOME/.local/share/hypr-plugins/hypr-kinetic-scroll/hypr-kinetic-scroll.so 2>/dev/null || true")
  hl.exec_cmd("~/.config/hypr/scripts/rice-layout.sh --boot")
  hl.exec_cmd("fcitx5 -d --replace")
  -- Microsoft Teams (desktop app): chạy nền từ lúc đăng nhập, thu nhỏ xuống tray
  -- để nhận thông báo mà không chiếm màn hình. Mở lại bằng launcher "Teams for Linux".
  hl.exec_cmd("sleep 8 && WINDOW__MINIMIZED=true $HOME/.local/bin/teams-for-linux --ozone-platform-hint=auto --enable-features=WaylandWindowDecorations,WebRTCPipeWireCapturer --enable-wayland-ime")
  -- Ferdium: Messenger (Facebook), Zalo, Outlook... chạy nền để nhận thông báo.
  -- Chỉ khởi động nếu CHƯA có tiến trình Ferdium nào. Nếu người dùng đã bấm mở
  -- Ferdium trong 12 giây đầu sau login thì bỏ qua, tránh mở trùng 2 lần.
  hl.exec_cmd("sleep 12 && pgrep -x ferdium >/dev/null || $HOME/.local/bin/ferdium --remote-debugging-port=9224 --ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime")
  -- startMinimized khiến webview tưởng vẫn đang hiển thị -> Messenger không báo.
  -- Hiện/ẩn cửa sổ 1 lần để webview chuyển sang "hidden" cho thông báo chạy.
  hl.exec_cmd("sleep 18 && $HOME/.local/bin/ferdium-tray-refresh")
  -- Vá cổng kiểm tra visibility/PWA trong webview Messenger để tin nhắn vẫn
  -- báo cả khi cửa sổ Ferdium đang mở (không cần thu xuống tray).
  -- Đồng thời chặn TikTok tự phát video khi webview mới load/chạy nền.
  -- Chạy trước Ferdium (10s) và tự chờ cổng debug mở, để bắt webview ngay khi
  -- TikTok vừa tạo — tránh cảnh video tự phát vài giây đầu.
  hl.exec_cmd("sleep 10 && pgrep -f '^node /home/link/.local/bin/ferdium-force-notify' >/dev/null || node $HOME/.local/bin/ferdium-force-notify.mjs >> $HOME/.local/state/ferdium-force-notify.log 2>&1")
  -- Video wallpaper: do live-wallpaper.service tự chờ compositor sẵn sàng rồi chạy.
  -- (Trước đây restart ở đây làm mpvpaper bị kill + khởi động lại ngay lúc login.)
end)
