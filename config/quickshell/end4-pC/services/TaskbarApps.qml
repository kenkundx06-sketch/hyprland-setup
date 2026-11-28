pragma Singleton

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Wayland

Singleton {
    id: root

    function isPinned(appId) {
        if (!appId) return false;
        const needle = appId.toLowerCase();
        return (Config.options.dock.pinnedApps ?? []).some(id => id.toLowerCase() === needle);
    }

    function togglePin(appId) {
        if (!appId) return;
        const needle = appId.toLowerCase();
        const list = Config.options.dock.pinnedApps ?? [];
        if (root.isPinned(appId)) {
            Config.options.dock.pinnedApps = list.filter(id => id.toLowerCase() !== needle)
        } else {
            Config.options.dock.pinnedApps = list.concat([appId])
        }
    }

    // Một số app (thường là game Steam/Proton) dùng window class khác với tên
    // desktop entry. Ví dụ Stardew Valley chạy qua SMAPI có class
    // "StardewModdingAPI", trong khi file .desktop của nó tên "Stardew Valley".
    // Nếu class không khớp entry nào, thử tìm entry game Steam có tên nằm
    // trong tiêu đề cửa sổ. Nhờ vậy dock hiện đúng icon, pin được, và bấm
    // icon lúc game đã tắt vẫn mở lại được.
    function resolveAppId(appId, title) {
        if (!appId) return appId;
        if (DesktopEntries.heuristicLookup(appId)) return appId;
        const t = (title ?? "").toLowerCase();
        if (t.length === 0) return appId;
        // Lúc quickshell vừa khởi động, danh sách desktop entry có thể chưa
        // sẵn sàng; bỏ qua để binding không bị lỗi.
        const entries = DesktopEntries.applications?.values;
        if (!entries) return appId;
        let best = null;
        for (const entry of entries) {
            const launchCommand = (entry.execString ?? "") + " " + (entry.command ?? []).join(" ");
            if (!/steam:\/\/rungameid\//i.test(launchCommand)) continue;
            const name = (entry.name ?? "").toLowerCase();
            // Chỉ nhận khi tiêu đề bắt đầu bằng tên game, tránh gộp nhầm
            // cửa sổ khác có nhắc tên game ở giữa tiêu đề (vd. terminal SMAPI).
            if (name.length < 4 || !t.startsWith(name)) continue;
            if (!best || name.length > best.name.length) best = entry;
        }
        return best ? best.id : appId;
    }

    property list<var> apps: {
        var map = new Map();

        // Pinned apps
        const pinnedApps = Config.options?.dock.pinnedApps ?? [];
        for (const appId of pinnedApps) {
            if (!appId) continue;
            const key = appId.toLowerCase();
            if (!map.has(key)) map.set(key, { appId: appId, pinned: true, toplevels: [] });
        }

        // Separator
        if (pinnedApps.length > 0) {
            map.set("separator", { appId: "SEPARATOR", pinned: false, toplevels: [] });
        }

        // Ignored apps
        const ignoredRegexStrings = Config.options?.dock.ignoredAppRegexes ?? [];
        const ignoredRegexes = ignoredRegexStrings.map(pattern => new RegExp(pattern, "i"));
        // Open windows
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (ignoredRegexes.some(re => re.test(toplevel.appId))) continue;
            const appId = root.resolveAppId(toplevel.appId, toplevel.title);
            const key = appId.toLowerCase();
            if (!map.has(key)) map.set(key, { appId: appId, pinned: false, toplevels: [] });
            map.get(key).toplevels.push(toplevel);
        }

        var values = [];

        for (const [key, value] of map) {
            values.push(appEntryComp.createObject(null, { appId: value.appId, toplevels: value.toplevels, pinned: value.pinned }));
        }

        return values;
    }

    component TaskbarAppEntry: QtObject {
        id: wrapper
        required property string appId
        required property list<var> toplevels
        required property bool pinned
    }
    Component {
        id: appEntryComp
        TaskbarAppEntry {}
    }
}
