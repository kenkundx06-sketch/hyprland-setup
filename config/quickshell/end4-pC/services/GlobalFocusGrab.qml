pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.services

/**
 * Manages a HyprlandFocusGrab that's to be shared by all windows.
 * "Persistent" is for windows that should always be included but not closed on dismiss, like bar and onscreen keyboard.
 * "Dismissable" is for stuff like sidebars.
 **/
 
Singleton {
    id: root

    signal dismissed()

    // NOTE: plain JS arrays on purpose. A `list<var>` property does not emit
    // changed signals when mutated with push()/splice(), so bindings such as
    // `active` and `windows` below would never update after the first time.
    property var persistent: []
    property var dismissable: []

    function dismiss() {
        root.dismissable = [];
        root.dismissed();
    }


    function addPersistent(window) {
        if (root.persistent.indexOf(window) === -1) {
            root.persistent = [...root.persistent, window];
        }
    }

    function removePersistent(window) {
        root.persistent = root.persistent.filter(w => w !== window);
    }

    function addDismissable(window) {
        if (root.dismissable.indexOf(window) === -1) {
            root.dismissable = [...root.dismissable, window];
        }
    }

    function removeDismissable(window) {
        root.dismissable = root.dismissable.filter(w => w !== window);
    }

    HyprlandFocusGrab {
        id: grab
        // Keep this list stable while the grab is active: changing it makes
        // Hyprland commit the grab again, which re-runs simulateMouseMovement()
        // and can drop the grab (closing the panel) depending on where the
        // pointer happens to be.
        windows: [...root.dismissable, ...root.persistent]
        active: WM.compositor === "hyprland" && root.dismissable.length > 0
        onCleared: () => {
            root.dismiss();
        }
    }
}
