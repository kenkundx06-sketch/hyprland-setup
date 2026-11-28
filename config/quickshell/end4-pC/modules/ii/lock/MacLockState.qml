// Shared state for the MacLock UI ported into end-4.
//
// MacLock used to run as its own Quickshell config (its own shell.qml held a
// `lockState` object, its own PAM context and its own WlSessionLock). Here the
// visual layer is the same, but the state object is backed by end-4's
// LockContext: password checks, attempt limits, keyring unlock and fingerprint
// unlock all keep going through the shell, so the lock behaves exactly like the
// rest of end-4. Only the lookups and little UI timers that the MacLock UI
// reads are kept.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.panels.lock
import "mac/I18n.js" as I18n

Item {
    id: st
    required property LockContext context
    visible: false

    property var now: new Date()
    property string userName: Quickshell.env("USER") || ""
    property string avatar: ""
    property int wifiLevel: -1              // -1 unknown/hidden, 0 off, 1..3 bars
    property bool ethernet: false

    property string pass: ""
    readonly property bool busy: context.unlockInProgress
    property int fails: 0
    property string message: ""
    property bool engaged: false
    property bool unlocking: false

    property string mediaSlot: "top"
    property bool capsLock: false
    property bool use24h: true
    property var clockCfg: ({})
    property bool artBg: true
    property bool sounds: false
    property string npMode: Quickshell.env("MACLOCK_NP") || (Quickshell.env("MACLOCK_ART") === "1" ? "art" : "")

    // ── wallpaper: prefer end-4's own lock wallpaper / desktop wallpaper. The
    //    MacShell video file is only used when the desktop itself is a still image.
    property string macshellVideo: ""
    readonly property string lockWall: Config.options.background.lockWall ?? ""
    readonly property string desktopWall: Config.options.background.wallpaperPath ?? ""
    readonly property bool desktopWallIsVideo: /\.(mp4|webm|mkv|avi|mov)$/i.test(desktopWall)
    property string wallpaper: lockWall !== "" ? lockWall : (desktopWallIsVideo ? "" : desktopWall)
    property string wallpaperVideo: lockWall !== "" ? "" : (desktopWallIsVideo ? desktopWall : macshellVideo)

    // ── password ────────────────────────────────────────────────────────────
    // The text is owned here (as in MacLock, where it never disappears while
    // you are still typing). It is handed to end-4 only on submit, so end-4's
    // PAM + keyring path runs unchanged.
    function submit() {
        if (busy || unlocking || pass.length === 0) return;
        message = "";
        context.currentText = pass;
        context.tryUnlock();
    }
    function poke() {
        engaged = true;
        idleTimer.restart();
    }
    function setMediaSlot(v) {
        if (v === mediaSlot) return;
        mediaSlot = v;
        saveProc.command = ["sh", "-c", "mkdir -p \"$HOME/.config/maclock\" && printf '{\\n  \"mediaSlot\": \"%s\"\\n}\\n' \"$1\" > \"$HOME/.config/maclock/settings.json\"", "sh", v];
        saveProc.running = true;
    }
    function sound(name) {
        if (sounds)
            Quickshell.execDetached(["pw-play", "--volume=0.7", Quickshell.env("HOME") + "/.local/share/sounds/macshell/" + name + ".wav"]);
    }

    // end-4's lock context reports the authentication result
    property Connections contextConn: Connections {
        target: st.context
        function onAuthenticationSucceeded() {
            st.unlocking = true;
            st.sound("unlock");
        }
        function onShowFailureChanged() {
            if (!st.context.showFailure) return;
            st.pass = "";
            st.message = I18n.tr("Incorrect password");
            st.fails++;
            st.msgTimer.restart();
        }
        // end-4 clears currentText on failure / reset: mirror that here
        function onCurrentTextChanged() {
            if (st.context.currentText === "" && st.pass !== "") st.pass = "";
        }
    }

    // ── Caps Lock (Hyprland's own state, not the LEDs) ──────────────────────
    // Queried once when the lock opens (Caps Lock might already be on). After
    // that the lock screen owns the keyboard, so MacLockUi flips this on the
    // key event — polling `hyprctl devices` every 700 ms meant two extra
    // processes per second for as long as the screen stayed locked.
    property Process capsProc: Process {
        running: true
        command: ["sh", "-c", "hyprctl devices -j 2>/dev/null | jq -r '[.keyboards[] | select(.main) | .capsLock] | any'"]
        stdout: StdioCollector {
            onStreamFinished: st.capsLock = text.trim() === "true"
        }
    }
    function toggleCaps() { capsLock = !capsLock; }

    // ── clock ───────────────────────────────────────────────────────────────
    property Timer clockTimer: Timer {
        interval: 1000; repeat: true; running: true; triggeredOnStart: true
        onTriggered: st.now = new Date()
    }
    property Timer idleTimer: Timer {
        interval: 9000
        onTriggered: if (st.pass.length === 0 && !st.busy) st.engaged = false
    }
    property Timer msgTimer: Timer {
        interval: 3500
        onTriggered: st.message = ""
    }

    property Process saveProc: Process {}

    // ── one-shot lookups: real name, avatar, wifi, settings ─────────────────
    property Process profileProc: Process {
        running: true
        command: ["sh", "-c",
            "n=$(getent passwd \"$USER\" | cut -d: -f5 | cut -d, -f1); printf '%s\\n' \"${n:-$USER}\"; "
            + "for a in \"$HOME/.face\" \"$HOME/.face.icon\" \"/var/lib/AccountsService/icons/$USER\"; do [ -f \"$a\" ] && { printf '%s' \"$a\"; break; }; done; echo; "
            + "if [ \"$(nmcli radio wifi 2>/dev/null)\" = enabled ]; then s=$(nmcli -t -f ACTIVE,SIGNAL dev wifi 2>/dev/null | grep '^yes' | head -n1 | cut -d: -f2); "
            + "[ -n \"$s\" ] && printf '%s' \"$s\" || printf 0; else printf -- -1; fi; echo; "
            + "nmcli -t -f TYPE,STATE dev 2>/dev/null | grep -q '^ethernet:connected$' && echo eth || echo -; "
            + "jq -r '.mediaSlot // \"top\"' \"$HOME/.config/maclock/settings.json\" 2>/dev/null || echo top; "
            + "[ \"$(jq -r '.uiSounds' \"$HOME/.config/macbar/settings.json\" 2>/dev/null)\" != false ] && [ ! -f \"${XDG_RUNTIME_DIR:-/tmp}/macshell-gaming.state\" ] && echo snd || echo -; "
            + "jq -r '.lockArtBackground' \"$HOME/.config/macbar/settings.json\" 2>/dev/null || echo true; "
            + "jq -r '.use24h' \"$HOME/.config/macbar/settings.json\" 2>/dev/null || echo true; "
            + "jq -r '.language // \"auto\"' \"$HOME/.config/macbar/settings.json\" 2>/dev/null || echo auto; "
            + "jq -c '{f: .lockClockFont, w: .lockClockWeight, m: .lockClockMaterial, d: .lockClockDate, i: .lockClockIntensity, c: .lockClockTint}' \"$HOME/.config/macbar/settings.json\" 2>/dev/null || echo '{}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n");
                if ((l[0] || "").trim() !== "") st.userName = l[0].trim();
                st.avatar = (l[1] || "").trim();
                var s = parseInt((l[2] || "-1").trim());
                st.wifiLevel = isNaN(s) || s < 0 ? -1 : (s === 0 ? 0 : (s > 66 ? 3 : (s > 33 ? 2 : 1)));
                st.ethernet = (l[3] || "").trim() === "eth";
                st.mediaSlot = (l[4] || "top").trim() === "bottom" ? "bottom" : "top";
                st.sounds = (l[5] || "").trim() === "snd";
                st.artBg = (l[6] || "true").trim() !== "false";
                st.use24h = (l[7] || "true").trim() !== "false";
                var lang = (l[8] || "auto").trim();
                Qt.uiLanguage = (lang === "auto" || lang === "null") ? "" : lang;
                if (!Quickshell.env("MACLOCK_CLOCK")) {
                    try { st.clockCfg = JSON.parse((l[9] || "{}").trim() || "{}"); } catch (e) { }
                }
                st.sound("lock");
            }
        }
    }

    // animated wallpaper set by MacShell (used only if the desktop wallpaper is a still image)
    property Process videoProc: Process {
        running: true
        command: ["sh", "-c",
            "v=$(cat \"$HOME/.config/macshell/wallpaper-video-play\" 2>/dev/null); "
            + "[ -f \"$v\" ] || v=$(cat \"$HOME/.config/macshell/wallpaper-video\" 2>/dev/null); "
            + "[ -f \"$v\" ] && printf '%s' \"$v\""]
        stdout: StdioCollector {
            onStreamFinished: st.macshellVideo = text.trim()
        }
    }
}
