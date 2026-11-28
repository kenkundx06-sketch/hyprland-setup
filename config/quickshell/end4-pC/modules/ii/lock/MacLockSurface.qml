// The macOS lock screen (MacLock) as a lock surface inside end-4.
//
// It replaces end-4's old LockSurface in Lock.qml: same WlSessionLock, same
// LockContext (PAM, keyring, fingerprints), same multi-monitor handling — only
// the visual layer is MacLock's. The heavy part (glass shaders, blurred
// backdrop that is only re-rendered when it changes) is ported 1:1 from
// ~/.config/quickshell/MacLock so it looks identical.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.modules.common.panels.lock
import "mac" as MacUI

Item {
    id: surface
    required property LockContext context

    // one monitor gets the full macOS layout (clock, media, avatar, password),
    // the others show the wallpaper + clock. Use the monitor that was focused
    // when the lock opened, like MacLock did.
    readonly property ShellScreen surfaceScreen: {
        var it = surface.parent;
        while (it && it.screen === undefined) it = it.parent;
        return (it && it.screen) ? it.screen : null;
    }
    readonly property bool isPrimary: {
        if (!surfaceScreen) return true;
        if (Quickshell.screens.length <= 1) return true;
        var fm = Hyprland.focusedMonitor;
        return !fm || fm.name === surfaceScreen.name;
    }

    // let the UI play its fade/zoom-out before end-4 really drops the lock
    Component.onCompleted: {
        context.unlockDelay = 430;
        ui.forceActiveFocus();
    }
    Component.onDestruction: context.unlockDelay = 0

    // "Open Runde" is loaded once by Lock.qml (see the FontLoaders there).

    MacLockState {
        id: state
        context: surface.context
    }

    MacUI.MacLockUi {
        id: ui
        anchors.fill: parent
        st: state
        isPrimary: surface.isPrimary
        pixelRatio: surface.surfaceScreen ? surface.surfaceScreen.devicePixelRatio : 1
    }

    Connections {
        target: surface.context
        function onShouldReFocus() {
            ui.forceActiveFocus();
        }
    }
}
