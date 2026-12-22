import QtQuick

// Niri port: GlobalShortcut (Hyprland-only) replaced with a no-op stub.
// Shortcuts are exposed via IPC handlers instead (see daemons/Shortcuts.qml).
Item {
    id: root

    property string name: ""
    property string description: ""
    property string appid: "caelestia"

    signal pressed()
    signal released()
}
