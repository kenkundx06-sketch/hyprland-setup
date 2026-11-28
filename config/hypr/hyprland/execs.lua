-- put former exec-once commands inside the func and former exec commands outside
hl.on("hyprland.start", function ()

    -- Bar, wallpaper
    hl.exec_cmd("$HOME/.config/hypr/hyprland/scripts/start_geoclue_agent.sh")
    -- Ép quickshell dùng text-input-v3 của Wayland (QT_IM_MODULE=wayland) thay vì
    -- module fcitx5-qt (DBus). Nhờ vậy fcitx5 bám theo focus bàn phím của compositor,
    -- hoạt động ổn định trong các layer surface (sidebar, overview, lock...).
    hl.exec_cmd("env QT_IM_MODULE=wayland $HOME/.local/bin/shell-autostart")
    -- Video wallpaper: do systemd user service quan ly (xem custom/scripts/live-wallpaper.sh)
    -- hl.exec_cmd("$HOME/.config/hypr/custom/scripts/__restore_video_wallpaper.sh")

    -- Core components (authentication, lock screen, notification daemon)
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("dbus-update-activation-environment --all")
    hl.exec_cmd("sleep 1 && dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP") -- Some fix idk

    -- Audio (trễ 10s: lúc boot EasyEffects nạp plugin/preset ngốn ~50% CPU,
    -- trùng đúng lúc quickshell + browser đang khởi động)
    hl.exec_cmd("sleep 10 && easyeffects --hide-window --service-mode")

    -- Clipboard: history
    --hl.exec_cmd("wl-paste --watch cliphist store")
    hl.exec_cmd("wl-paste --type text --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
    hl.exec_cmd("wl-paste --type image --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")

    -- Cursor
    hl.exec_cmd("hyprctl setcursor Bibata-Modern-Classic 24")
end)
