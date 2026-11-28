# hyprland-setup

Bản backup toàn bộ setup Hyprland đang chạy: config compositor, shell Quickshell
(end4-pC), theme, script tiện ích, wallpaper và danh sách package.

Mục đích: cài lại máy / đổi máy vẫn dựng lại được đúng giao diện và hành vi.

## Nội dung

| Thư mục | Nguồn | Ghi chú |
|---|---|---|
| `config/hypr` | `~/.config/hypr` | Toàn bộ config Hyprland (Lua), keybind, rule, hyprlock, hypridle, script |
| `config/quickshell/end4-pC` | `~/.config/quickshell/end4-pC` | Shell đang dùng, đã gồm các chỉnh sửa cá nhân (bỏ `.git`, `screenshots/`) |
| `config/illogical-impulse` | `~/.config/illogical-impulse` | Config + preset của shell |
| `config/kitty`, `fcitx5`, `Kvantum`, `gtk-*`, `matugen`, ... | `~/.config/...` | Theme, terminal, bộ gõ, font, màu |
| `config/macbar`, `macdock`, `maclock`, `macwidgets`, `macshell`, `hypr-macshell` | `~/.config/...` | Config của bản MacShell (dự phòng) |
| `config/autostart`, `config/systemd` | `~/.config/...` | Tự chạy app + service user |
| `local/bin` | `~/.local/bin` | Script text (bỏ binary `agy`, `yt-dlp`, symlink AppImage) |
| `local/share/hypr-plugins/hypr-kinetic-scroll` | `~/.local/share/hypr-plugins` | Source plugin cuộn quán tính cho touchpad (không kèm `.so`) |
| `wallpapers` | `~/Pictures/Wallpapers` | Chỉ ảnh tĩnh, bỏ video live |
| `packages` | `pacman` | Danh sách package chính thức + AUR + toàn bộ |
| `system` | | Phiên bản Hyprland, kernel |

Không đưa vào repo: profile trình duyệt, cache, `~/.ssh`, token/API key, ảnh cá nhân
(`~/Pictures/avatar`, `~/.face`), video wallpaper live, file build `.so`.

## Cập nhật backup

Sau khi chỉnh config, chạy:

```bash
cd ~/hyprland-setup
./backup.sh          # copy config hiện tại vào repo
git status           # xem thay đổi
./backup.sh --push   # copy + commit + push lên GitHub
```

## Khôi phục lên máy mới

```bash
git clone https://github.com/<user>/hyprland-setup.git
cd hyprland-setup
./install.sh          # xem trước
./install.sh --apply  # ghi thật (config cũ được sao lưu vào ~/.config-backup-<ngày>)
```

Sau đó cài package theo hướng dẫn in ra, rồi:

```bash
# Build lại plugin cuộn quán tính cho đúng phiên bản Hyprland đang cài
make -C ~/.local/share/hypr-plugins/hypr-kinetic-scroll
hyprctl plugin load ~/.local/share/hypr-plugins/hypr-kinetic-scroll/hypr-kinetic-scroll.so
```

Đăng xuất / đăng nhập lại. `~/.config/hypr/custom/execs.lua` đã tự nạp plugin mỗi
lần login.

## Lưu ý

- Setup đang chạy trên **Hyprland 0.57.2**. Plugin là binary ABI-specific: sau khi
  cập nhật Hyprland phải `make` lại, nếu không plugin sẽ không nạp (không ảnh
  hưởng đăng nhập).
- Shell `end4-pC` dựa trên [pctrade/end4-pC](https://github.com/pctrade/end4-pC)
  (fork của end-4/dots-hyprland). Repo này lưu nguyên working tree đã chỉnh.
- `config/hypr/custom/general.lua` chứa các tinh chỉnh cảm giác:
  `input:sensitivity = 0.2`, `input:scroll_factor = 1.5` (chuột),
  `input:touchpad:scroll_factor = 0.7` (trackpad).
- Repo **public**: không chứa mật khẩu, token hay API key. Nếu thêm config mới có
  secret, phải loại ra trước khi push.
