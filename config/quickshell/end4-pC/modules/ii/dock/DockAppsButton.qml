import qs.modules.common
import qs.modules.common.widgets
import Quickshell
import QtQuick
import QtQuick.Layouts

DockButton {
    visible: Config.options.dock.showAppsButton
    Layout.topMargin: 0
    Layout.leftMargin: 0
    innerInset: DockStyle.appsButtonInnerInset
    outerInset: DockStyle.appsButtonOuterInset

    // Dùng icon lưới màu của theme (view-app-grid) giống Launchpad của
    // MacShell, thay cho ký tự Material "apps" đơn sắc.
    contentItem: Image {
        anchors.fill: parent
        anchors.margins: Math.max(1, Math.round((DockStyle.buttonBase - DockStyle.iconSize * 0.85) / 2))
        source: Quickshell.iconPath("view-app-grid", true)
        sourceSize.width: Math.round(DockStyle.buttonBase * 2)
        sourceSize.height: Math.round(DockStyle.buttonBase * 2)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
    }
}
