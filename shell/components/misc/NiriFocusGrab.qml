import QtQuick
import qs.services

/**
 * Niri equivalent of HyprlandFocusGrab.
 *
 * Niri does not implement hyprland_focus_grab_v1, so focus loss is detected
 * via the niri IPC event stream (window focus / workspace activation / overview)
 * and via clicks on empty desktop handled by Interactions.qml.
 */
QtObject {
    id: root

    property bool active: false
    property var windows: []
    signal cleared()

    Connections {
        target: Hypr

        function onFocusMovedAway(): void {
            if (root.active)
                root.cleared();
        }
    }
}
