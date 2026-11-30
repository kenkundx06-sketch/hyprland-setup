pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// LowEffects — cờ "giảm hiệu ứng" do chế độ tiết kiệm pin bật.
//
// power-eco.sh ghi 1/0 vào ~/.local/state/power-eco/low-effects khi rút/cắm sạc.
// Dock đọc cờ này để tắt phóng to icon và tắt lớp kính (shader chạy liên tục)
// khi dùng pin. Các hiệu ứng khác giữ nguyên.
Singleton {
    id: root

    property bool enabled: false
    readonly property string flagPath: `${Quickshell.env("HOME")}/.local/state/power-eco/low-effects`

    FileView {
        id: flagView
        path: root.flagPath
        watchChanges: true
        onLoaded: root.enabled = (flagView.text().trim() === "1")
        onFileChanged: flagView.reload()
    }

    IpcHandler {
        target: "lowEffects"

        function get(): string {
            return root.enabled ? "on" : "off"
        }
    }
}
