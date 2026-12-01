import qs.modules.common
import qs.modules.common.widgets
import Quickshell
import QtQuick
import QtQuick.Layouts

// Launchpad / app-grid button. Renders through DockAppIcon so it gets exactly
// the same 85% glyph scale and centring as every other Dock icon (MacShell
// draws its Apps tile the same way), instead of a one-off Image that ended up
// larger than the rest of the row.
DockButton {
    visible: Config.options.dock.showAppsButton
    Layout.topMargin: 0
    Layout.leftMargin: 0
    innerInset: DockStyle.iconInset
    outerInset: DockStyle.iconInset
    magnifiable: true

    contentItem: DockAppIcon {
        anchors.centerIn: parent
        iconSource: Quickshell.iconPath("view-app-grid", true)
        windowCount: 0
        active: false
    }
}
