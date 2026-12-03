-- ######## Bố cục rice (link) ########
-- 6 cửa sổ kitty nổi, vị trí/kích thước cố định trên workspace 1.
-- Tọa độ tính theo pixel logic của màn hình 1920x1080 (3840x2160 @ scale 2).

-- Cột 1: fastfetch (trên) / btop (dưới)
hl.window_rule({match = {class = "^rice-ff$" },     float = true })
hl.window_rule({match = {class = "^rice-ff$" },     size = {947, 527} })
hl.window_rule({match = {class = "^rice-ff$" },     move = {9, 9} })

hl.window_rule({match = {class = "^rice-btop$" },   float = true })
hl.window_rule({match = {class = "^rice-btop$" },   size = {947, 527} })
hl.window_rule({match = {class = "^rice-btop$" },   move = {9, 544} })

-- Cột 2: cmatrix (trên) / cava (dưới)
hl.window_rule({match = {class = "^rice-matrix$" }, float = true })
hl.window_rule({match = {class = "^rice-matrix$" }, size = {486, 527} })
hl.window_rule({match = {class = "^rice-matrix$" }, move = {964, 9} })

hl.window_rule({match = {class = "^rice-cava$" },   float = true })
hl.window_rule({match = {class = "^rice-cava$" },   size = {486, 527} })
hl.window_rule({match = {class = "^rice-cava$" },   move = {964, 544} })

-- Cột 3: pipes.sh (trên) / lavat (dưới)
hl.window_rule({match = {class = "^rice-pipes$" },  float = true })
hl.window_rule({match = {class = "^rice-pipes$" },  size = {453, 527} })
hl.window_rule({match = {class = "^rice-pipes$" },  move = {1458, 9} })

hl.window_rule({match = {class = "^rice-lavat$" },  float = true })
hl.window_rule({match = {class = "^rice-lavat$" },  size = {453, 527} })
hl.window_rule({match = {class = "^rice-lavat$" },  move = {1458, 544} })

-- ######## Hieu nang cho 6 o rice ########
-- Cac o kitty de trong suot (background_opacity 0.92) nen moi frame Hyprland phai blur.
-- Tat blur cho rieng chung: gan nhu khong thay khac (chi 8% trong suot) nhung nhe hon nhieu.
hl.window_rule({match = {class = "^rice-.*$" }, no_blur = true })

-- ######## Hieu nang cho Dock ########
-- Tat blur cho dock de Hyprland khong phai re-blur video wallpaper (mpvpaper 1440p60)
-- lien tuc moi khung hinh phia sau dock khi o desktop trong.
hl.layer_rule({ match = { namespace = "quickshell:dock" }, blur = false })

-- ######## Hieu nang cho Bar Popups ########
-- Tat animation mac dinh cua Hyprland va tat blur thua cho cac popup cua thanh bar
hl.layer_rule({ match = { namespace = "quickshell:popup.*" }, no_anim = true })
hl.layer_rule({ match = { namespace = "quickshell:popup.*" }, blur = false })
hl.layer_rule({ match = { namespace = "quickshell:popup.*" }, ignore_alpha = 1 })

-- ######## MacShell: blur cho các lớp kính (Liquid Glass) ########
-- Chỉ áp dụng khi current-shell = macshell để không ảnh hưởng end-4.
local mac_state = io.open(HOME .. "/.config/hypr/current-shell", "r")
if mac_state then
    local active = mac_state:read("*a"):gsub("%s+", "")
    mac_state:close()
    if active == "macshell" then
        hl.layer_rule({ name = "macdock",  match = { namespace = "macdock"  }, blur = true, ignore_alpha = 0.2,  no_anim = true })
        hl.layer_rule({ name = "macspot",  match = { namespace = "macspot"  }, blur = true, ignore_alpha = 0.05, no_anim = true })
        hl.layer_rule({ name = "macbarbg", match = { namespace = "macbarbg" }, blur = true, ignore_alpha = 0.05, no_anim = true })
        hl.layer_rule({ name = "macshot",  match = { namespace = "macshot"  }, no_anim = true })
    end
end

-- ######## Cửa sổ nổi kiểu kính (glass float) ########
-- Script glass-float.sh (SUPER + ALT + G) bật/tắt cho từng cửa sổ.
-- Nếu muốn một app LUÔN mở dạng nổi + kính, thêm class (regex Lua) vào danh sách dưới.
local glass_float_apps = {
    "^io\\.bassi\\.Amberol$", -- trình phát nhạc
    -- "^org\\.kde\\.dolphin$", -- Dolphin
    -- "^brave-browser$",       -- Brave
}

for _, cls in ipairs(glass_float_apps) do
    hl.window_rule({ match = { class = cls }, float = true })
    hl.window_rule({ match = { class = cls }, center = true })
    hl.window_rule({ match = { class = cls }, size = { "(monitor_w*0.70)", "(monitor_h*0.78)" } })
    hl.window_rule({ match = { class = cls }, opacity = "0.94 0.88" })
    hl.window_rule({ match = { class = cls }, opaque = false })
    hl.window_rule({ match = { class = cls }, no_blur = false })
    hl.window_rule({ match = { class = cls }, rounding = 24 })
end
