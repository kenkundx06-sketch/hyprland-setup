pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.panels.lock
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

LockScreen {
    id: root

    // MacLock's UI font, loaded once at startup instead of when the lock first
    // appears: loading it lazily made the first lock frames fall back to another
    // font (and cost ~100 ms right when the fade-in starts).
    FontLoader { id: uiFontRegular; source: Qt.resolvedUrl("mac/fonts/OpenRunde-Regular.otf") }
    FontLoader { id: uiFontSemibold; source: Qt.resolvedUrl("mac/fonts/OpenRunde-Semibold.otf") }

    property var savedWorkspaces: ({})
    property var pushedTargets: ({})
    property string lastProcessedLockWall: ""
    property bool lastProcessedDarkmode: Appearance.m3colors.darkmode

    // Glide to an empty workspace first (end-4's old lock behaviour), then let
    // the lock fade in on top of it. The surface itself needs ~0.5 s before its
    // first frame, so the slide is already visible while that happens; 200 ms
    // is enough to have the desktop moving before the lock starts covering it.
    lockDelay: 200
    onLockRequested: root.pushWorkspaces()

    function occupiedWorkspaceIds() {
        var ids = new Set()
        var list = Hyprland.workspaces.values
        for (var k = 0; k < list.length; ++k) {
            if ((list[k].toplevels?.values?.length ?? 0) > 0) {
                ids.add(list[k].id)
            }
        }
        return ids
    }

    function nearestEmptyWorkspace(from, taken) {
        var id = Math.max(from, 0) + 1
        while (taken.has(id)) {
            id++
        }
        return id
    }

    function pushWorkspaces() {
        var currents = {}
        var taken = root.occupiedWorkspaceIds()
        for (var i = 0; i < Quickshell.screens.length; ++i) {
            var current = Hyprland.monitorFor(Quickshell.screens[i])?.activeWorkspace?.id
            if (current == undefined) {
                return
            }
            currents[Quickshell.screens[i].name] = current
            taken.add(current)
        }

        var saved = {}
        var targets = {}
        // No animation override here: the user's own workspace animation
        // (custom/general.lua) is what should play, and it is what lockDelay
        // is timed against. Overriding it made every lock use a 700 ms slide.
        var batch = ""
        for (var name in currents) {
            if (root.pushedTargets[name] === currents[name]) {
                saved[name] = root.savedWorkspaces[name]
                targets[name] = currents[name]
                continue
            }
            var target = root.nearestEmptyWorkspace(currents[name], taken)
            taken.add(target)
            saved[name] = currents[name]
            targets[name] = target
            batch += `hyprctl dispatch 'hl.dsp.focus({monitor="${name}"})'; hyprctl dispatch 'hl.dsp.focus({workspace=${target}})';`
        }
        root.savedWorkspaces = saved
        root.pushedTargets = targets
        Quickshell.execDetached(["bash", "-c", batch])
    }

    Timer {
        id: restoreTimer
        interval: 150
        repeat: false
        onTriggered: {
            var batch = ""
            for (var j = 0; j < Quickshell.screens.length; ++j) {
                var monName = Quickshell.screens[j].name
                var wsId = root.savedWorkspaces[monName]
                if (wsId !== undefined) {
                    batch += `hyprctl dispatch 'hl.dsp.focus({monitor="${monName}"})'; hyprctl dispatch 'hl.dsp.focus({workspace=${wsId}})';`
                }
            }
            root.pushedTargets = ({})
            if (batch.length > 0) {
                Quickshell.execDetached(["bash", "-c", batch])
            }
        }
    }

    // macOS-style lock screen ported from MacLock (replaces the old LockSurface)
    lockSurface: MacLockSurface {
        context: root.context
    }

    Process {
        id: lockThemeProc
        command: ["bash", "-c",
            `${Directories.wallpaperSwitchScriptPath} --mode ${Appearance.m3colors.darkmode ? "dark" : "light"} --colors_lock --image '${Config.options.background.lockWall}'`
        ]
        onExited: {
            MaterialThemeLoader.useLockTheme()
            root.lastProcessedLockWall = Config.options.background.lockWall
            root.lastProcessedDarkmode = Appearance.m3colors.darkmode
        }
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            var wallChanged = Config.options.background.lockWall !== root.lastProcessedLockWall
            var modeChanged = Appearance.m3colors.darkmode !== root.lastProcessedDarkmode

            if (GlobalStates.screenLocked) {
                if (Config.options.background.lockWall !== "" && (wallChanged || modeChanged)) {
                    lockThemeProc.running = true
                } else if (Config.options.background.lockWall !== "") {
                    MaterialThemeLoader.useLockTheme()
                }
                
                // Workspaces are pushed in onLockRequested(), before the lock
                // surface is mapped, so the empty desktop is what slides away.
            } else {
                if (Config.options.background.lockWall !== "") {
                    MaterialThemeLoader.useLiveTheme()
                }
                // Slide back to the workspace that was active before locking.
                if (WM.compositor !== "niri") restoreTimer.start()
            }
        }
    }

    // ── development preview ─────────────────────────────────────────────────
    // `END4_LOCK_PREVIEW=1 qs -c end4-pC` (or `ipc call lockpreview toggle`)
    // draws the lock screen as a normal overlay so it can be checked without
    // locking the session. It does not grab the keyboard unless
    // END4_LOCK_PREVIEW_KB=1, so typing keeps going to the focused window.
    property bool preview: Quickshell.env("END4_LOCK_PREVIEW") === "1"
    property bool previewKeys: Quickshell.env("END4_LOCK_PREVIEW_KB") === "1"
    IpcHandler {
        target: "lockpreview"
        function toggle(): void {
            root.preview = !root.preview;
        }
        function toggleKeys(): void {
            root.previewKeys = !root.previewKeys;
        }
    }
    Variants {
        model: root.preview ? Quickshell.screens : []
        delegate: PanelWindow {
            id: previewWindow
            required property var modelData
            screen: modelData
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "end4-lock-preview"
            WlrLayershell.keyboardFocus: root.previewKeys
                && previewWindow.modelData.name === (Quickshell.screens[0]?.name ?? "")
                ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            MacLockSurface {
                anchors.fill: parent
                context: root.context
            }
        }
    }

    Connections {
        target: root.context
        function onUnlocked() {
            if (root.preview) {
                root.preview = false;
            }
        }
    }
}
