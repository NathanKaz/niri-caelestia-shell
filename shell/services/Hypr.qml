pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.I18n

/**
 * Niri backend shim.
 *
 * Keeps the `Hypr` singleton name/API used across the shell, but sources
 * data from `niri msg -j` instead of Quickshell.Hyprland. This lets the
 * Caelestia shell run on niri with minimal changes to the rest of the code.
 */
Singleton {
    id: root

    // --- Public API expected by the shell ---------------------------------
    readonly property var toplevels: ({
        values: root._toplevels
    })
    readonly property var workspaces: ({
        values: root._workspaces
    })
    readonly property var monitors: ({
        values: root._monitors
    })
    readonly property bool usingLua: false

    readonly property var activeToplevel: {
        const t = root._focusedToplevel;
        if (!t)
            return null;
        // Mirror original behaviour: ignore special workspaces (niri has none).
        return t;
    }
    readonly property var focusedWorkspace: root._focusedWorkspace
    readonly property var focusedMonitor: root._focusedMonitor
    readonly property int activeWsId: focusedWorkspace?.id ?? 1

    readonly property var keyboard: root._keyboard
    readonly property bool capsLock: keyboard?.capsLock ?? false
    readonly property bool numLock: keyboard?.numLock ?? false
    readonly property string defaultKbLayout: keyboard?.layout ? keyboard.layout.split(",")[0] : "??"
    readonly property string kbLayoutFull: keyboard?.activeKeymap ?? Tr.trCtx("Unknown", "keyboard layout")
    readonly property string kbLayout: kbMap.get(kbLayoutFull) ?? (keyboard?.activeKeymapShort ?? "??")
    readonly property var kbMap: new Map()

    readonly property alias extras: extras
    readonly property var options: extras.options
    readonly property var devices: extras.devices

    property string lastSpecialWorkspace: ""

    signal configReloaded
    // Emitted when Niri reports that keyboard focus left our layer (focus moved
    // to a window, another workspace, or overview). Used to auto-close panels.
    signal focusMovedAway

    readonly property string niriBin: Quickshell.shellPath("bin/niri-ipc")

    function dispatch(request: string): void {
        // Best-effort mapping for common Hyprland dispatches used by the shell.
        // Most callers go through focusWorkspace/toggleSpecial instead.
        if (!request || request.length === 0)
            return;
        console.warn("Hypr.dispatch (niri shim): unsupported dispatch:", request);
    }

    function focusWorkspace(ws: var): void {
        // ws can be a numeric id, a name, or "special:..." (ignored on niri)
        if (ws === undefined || ws === null)
            return;
        const s = String(ws);
        if (s.startsWith("special:") || s === "special")
            return;
        const n = Number(s);
        if (!Number.isNaN(n) && n > 0) {
            Quickshell.execDetached([root.niriBin, "msg", "action", "focus-workspace", String(n)]);
            return;
        }
        // Try name match
        const match = root._workspaces.find(w => w.name === s);
        if (match)
            Quickshell.execDetached([root.niriBin, "msg", "action", "focus-workspace", String(match.idx ?? match.id)]);
    }

    function toggleSpecial(name: string): void {
        // Niri has no special workspaces. Toggle overview as a useful fallback.
        Quickshell.execDetached([root.niriBin, "msg", "action", "toggle-overview"]);
    }

    function cycleSpecialWorkspace(direction: string): void {
        // No-op on niri.
    }

    function monitorNames(): list<string> {
        return root._monitors.map(e => e.name);
    }

    function monitorFor(screen: ShellScreen): var {
        if (!screen)
            return root._focusedMonitor;
        const name = screen.name;
        return root._monitors.find(m => m.name === name) ?? root._focusedMonitor ?? null;
    }

    function trimWsName(name: string): string {
        if (!name)
            return "";
        return name.startsWith("special:") ? name.slice("special:".length) : name;
    }

    function toplevelsForWs(ws: int, ignoredTags = []): var {
        return root._toplevels.filter(t => t.workspace && t.workspace.id === ws && !isToplevelIgnored(t, ignoredTags));
    }

    function isToplevelIgnored(toplevel: var, ignoredTags = []): bool {
        const ipc = toplevel?.lastIpcObject;
        if (!ipc || !ipc.class || ipc.mapped === false)
            return true;
        if (!ignoredTags || ignoredTags.length === 0)
            return false;
        const tags = ipc.tags ?? [];
        return tags.some(tag => ignoredTags.includes(String(tag).replace(/\*$/, "")));
    }

    function reloadDynamicConfs(): void {
        // No hyprland dynamic confs on niri.
    }

    // --- Internal state ---------------------------------------------------
    property var _toplevels: []
    property var _workspaces: []
    property var _monitors: []
    property var _focusedToplevel: null
    property var _focusedWorkspace: null
    property var _focusedMonitor: null
    property var _keyboard: ({
        capsLock: false,
        numLock: false,
        layout: "",
        activeKeymap: Tr.trCtx("Unknown", "keyboard layout"),
        activeKeymapShort: "??",
        main: true
    })

    property bool _ready: false

    property bool _pendingWorkspaces: false
    property bool _pendingWindows: false
    property bool _pendingOutputs: false
    property bool _pendingKb: false

    function _scheduleRefresh(which: string): void {
        if (which === "all" || which === "outputs") root._pendingOutputs = true;
        if (which === "all" || which === "workspaces") root._pendingWorkspaces = true;
        if (which === "all" || which === "windows") root._pendingWindows = true;
        if (which === "all" || which === "kb") root._pendingKb = true;
        refreshTimer.restart();
    }

    function _refreshAll(): void {
        _scheduleRefresh("all");
    }

    function _updateFocused(): void {
        root._focusedWorkspace = root._workspaces.find(w => w.isFocused) ?? root._workspaces.find(w => w.isActive) ?? root._focusedWorkspace ?? null;
        const outName = root._focusedWorkspace?.monitor?.name ?? root._focusedWorkspace?.output ?? null;
        root._focusedMonitor = root._monitors.find(m => m.name === outName) ?? root._monitors[0] ?? null;
        root._focusedToplevel = root._toplevels.find(t => t.isFocused) ?? null;
    }

    function _mkWorkspace(w): var {
        // Normalize niri workspace to Hypr-like shape expected by the shell.
        const mon = root._monitors.find(m => m.name === w.output) ?? null;
        const name = w.name ?? String(w.idx ?? w.id);
        const niriId = w.id;
        const idx = w.idx ?? w.id;
        return {
            id: idx,           // shell-facing id (workspace index, used for focus/display)
            niriId: niriId,    // actual niri workspace id (used for window matching)
            idx: idx,
            name: name,
            output: w.output ?? "",
            isActive: !!w.is_active,
            isFocused: !!w.is_focused,
            isUrgent: !!w.is_urgent,
            monitor: mon,
            lastIpcObject: {
                windows: w.active_window_id ? 1 : 0,
                id: idx,
                name: name
            },
            // Some code expects workspace.toplevels.values
            toplevels: {
                values: root._toplevels.filter(t => t.workspace && (t.workspace.niriId === niriId || t.workspace.id === idx))
            }
        };
    }

    function _mkToplevel(win): var {
        const ws = root._workspaces.find(w => w.niriId === win.workspace_id) ?? null;
        const mon = ws?.monitor ?? null;
        const appId = win.app_id ?? win.appId ?? "";
        const title = win.title ?? "";
        const layout = win.layout ?? {};
        const windowSize = layout.window_size ?? [0, 0];
        const tileSize = layout.tile_size ?? [0, 0];
        // tile_pos_in_workspace_view is populated for tiled windows in scrolling layout
        const tilePos = layout.tile_pos_in_workspace_view;
        const at = Array.isArray(tilePos) ? [Math.round(tilePos[0]), Math.round(tilePos[1])] : [0, 0];
        const size = [Math.round(windowSize[0] || tileSize[0] || 0), Math.round(windowSize[1] || tileSize[1] || 0)];
        return {
            // identity
            id: win.id,
            address: String(win.id),
            title: title,
            appId: appId,
            isFocused: !!win.is_focused,
            isFloating: !!win.is_floating,
            isUrgent: !!win.is_urgent,
            workspace: ws ? {
                id: ws.id,
                niriId: ws.niriId,
                name: ws.name,
                idx: ws.idx
            } : null,
            monitor: mon,
            wayland: null, // niri windows are not HyprlandToplevels; preview degrades gracefully
            // Hyprland-compatible shape used by window info / workspace icons
            lastIpcObject: {
                address: String(win.id),
                "class": appId,
                title: title,
                initialTitle: title,
                initialClass: appId,
                pid: win.pid ?? -1,
                at: at,
                size: size,
                floating: !!win.is_floating,
                xwayland: false,
                pinned: false,
                fullscreen: win.is_fullscreen ? 2 : 0,
                mapped: true,
                tags: []
            }
        };
    }

    function _mkMonitor(outName, out): var {
        const activeWs = root._workspaces.find(w => w.output === outName && w.isActive) ?? root._workspaces.find(w => w.output === outName) ?? null;
        const focusedWs = root._workspaces.find(w => w.output === outName && w.isFocused) ?? activeWs;
        const modes = out?.modes ?? [];
        const currentMode = modes.find(m => m.is_current) ?? modes[0] ?? null;
        return {
            name: outName,
            id: out?.id ?? 0,
            x: out?.logical?.x ?? 0,
            y: out?.logical?.y ?? 0,
            width: out?.logical?.width ?? (currentMode?.width ?? 0),
            height: out?.logical?.height ?? (currentMode?.height ?? 0),
            scale: out?.logical?.scale ?? 1,
            focused: !!focusedWs?.isFocused,
            activeWorkspace: activeWs ? {
                id: activeWs.id,
                name: activeWs.name,
                toplevels: {
                    values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === activeWs.niriId)
                }
            } : null,
            lastIpcObject: {
                name: outName,
                specialWorkspace: {
                    name: "" // niri has no special workspaces
                }
            }
        };
    }

    Timer {
        id: refreshTimer
        interval: 75
        repeat: false
        onTriggered: root._flushRefresh()
    }

    function _flushRefresh(): void {
        if (root._pendingOutputs) {
            root._pendingOutputs = false;
            if (!outputsProc.running) outputsProc.running = true;
            else root._pendingOutputs = true; // retry after exit
        }
        if (root._pendingWorkspaces) {
            root._pendingWorkspaces = false;
            if (!workspacesProc.running) workspacesProc.running = true;
            else root._pendingWorkspaces = true;
        }
        if (root._pendingWindows) {
            root._pendingWindows = false;
            if (!windowsProc.running) windowsProc.running = true;
            else root._pendingWindows = true;
        }
        if (root._pendingKb) {
            root._pendingKb = false;
            if (!kbLayoutsProc.running) kbLayoutsProc.running = true;
            else root._pendingKb = true;
        }
        if (root._pendingOutputs || root._pendingWorkspaces || root._pendingWindows || root._pendingKb)
            refreshTimer.restart();
    }

    // --- niri event stream ------------------------------------------------
    Process {
        id: eventStream
        command: [root.niriBin, "msg", "-j", "event-stream"]
        running: true

        stdout: SplitParser {
            onRead: data => {
                if (!data || data.length === 0)
                    return;
                let ev;
                try {
                    ev = JSON.parse(data);
                } catch (e) {
                    return;
                }
                root._handleEvent(ev);
            }
        }

        onExited: (code, status) => {
            // Restart after a short delay if niri restarts or socket hiccups.
            restartTimer.restart();
        }
    }

    Timer {
        id: restartTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (!eventStream.running)
                eventStream.running = true;
        }
    }

    function _applyWorkspaces(list): void {
        const arr = Array.isArray(list) ? list : [];
        arr.sort((a, b) => {
            const ao = a.output ?? "";
            const bo = b.output ?? "";
            if (ao !== bo) return ao < bo ? -1 : 1;
            return (a.idx ?? a.id) - (b.idx ?? b.id);
        });
        root._workspaces = arr.map(w => root._mkWorkspace(w));
        root._toplevels = root._toplevels.map(t => {
            const wsNiriId = t.workspace?.niriId ?? -1;
            const ws = root._workspaces.find(w => w.niriId === wsNiriId) ?? root._workspaces.find(w => w.id === (t.workspace?.id ?? -1)) ?? null;
            return Object.assign({}, t, {
                workspace: ws ? { id: ws.id, niriId: ws.niriId, name: ws.name, idx: ws.idx } : t.workspace,
                monitor: ws?.monitor ?? t.monitor
            });
        });
        root._workspaces = root._workspaces.map(w => Object.assign({}, w, {
            toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId) },
            lastIpcObject: Object.assign({}, w.lastIpcObject, {
                windows: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId).length
            })
        }));
        root._monitors = root._monitors.map(m => {
            const activeWs = root._workspaces.find(w => w.output === m.name && w.isActive) ?? root._workspaces.find(w => w.output === m.name) ?? null;
            const focusedWs = root._workspaces.find(w => w.output === m.name && w.isFocused) ?? activeWs;
            return Object.assign({}, m, {
                focused: !!focusedWs?.isFocused,
                activeWorkspace: activeWs ? {
                    id: activeWs.id,
                    name: activeWs.name,
                    toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === activeWs.niriId) }
                } : null
            });
        });
        root._updateFocused();
    }

    function _applyWindows(list): void {
        const arr = Array.isArray(list) ? list : [];
        root._toplevels = arr.map(win => root._mkToplevel(win));
        root._workspaces = root._workspaces.map(w => Object.assign({}, w, {
            toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId) },
            lastIpcObject: Object.assign({}, w.lastIpcObject, {
                windows: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId).length
            })
        }));
        root._monitors = root._monitors.map(m => {
            const activeWs = root._workspaces.find(w => w.output === m.name && w.isActive) ?? root._workspaces.find(w => w.output === m.name) ?? null;
            return Object.assign({}, m, {
                activeWorkspace: activeWs ? {
                    id: activeWs.id,
                    name: activeWs.name,
                    toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === activeWs.niriId) }
                } : m.activeWorkspace
            });
        });
        root._updateFocused();
    }

    property var _focusedWindowId: null

    function _handleEvent(ev): void {
        // niri event-stream emits objects like {"WorkspacesChanged":{...}} or {"WindowFocusChanged":{...}}
        if (!ev || typeof ev !== "object")
            return;

        // Focus-out signals: close any keyboard-captured panels.
        if (ev.WindowFocusChanged !== undefined) {
            const id = ev.WindowFocusChanged;
            root._focusedWindowId = id ?? null;
            root.focusMovedAway();
            root._scheduleRefresh("windows");
            return;
        }
        if (ev.WorkspaceActivated !== undefined) {
            if (ev.WorkspaceActivated?.focused)
                root.focusMovedAway();
            root._scheduleRefresh("workspaces");
            return;
        }
        if (ev.OverviewOpenedOrClosed !== undefined) {
            if (ev.OverviewOpenedOrClosed?.is_open)
                root.focusMovedAway();
            return;
        }

        if (ev.WorkspacesChanged !== undefined) {
            const ws = ev.WorkspacesChanged?.workspaces;
            if (Array.isArray(ws)) { root._applyWorkspaces(ws); return; }
            root._scheduleRefresh("workspaces");
            return;
        }
        if (ev.WorkspaceActiveWindowChanged !== undefined || ev.WorkspaceUrgencyChanged !== undefined) {
            root._scheduleRefresh("workspaces");
            return;
        }
        if (ev.WindowsChanged !== undefined) {
            const wins = ev.WindowsChanged?.windows;
            if (Array.isArray(wins)) {
                const focused = wins.find(w => w.is_focused)?.id ?? null;
                if (focused !== null && focused !== root._focusedWindowId) {
                    root._focusedWindowId = focused;
                    root.focusMovedAway();
                }
                root._applyWindows(wins);
                return;
            }
            root._scheduleRefresh("windows");
            return;
        }
        if (ev.WindowOpenedOrChanged !== undefined || ev.WindowClosed !== undefined || ev.WindowUrgencyChanged !== undefined || ev.WindowLayoutsChanged !== undefined) {
            // Changes can be frequent; debounce. _applyWindows updates workspace counts.
            root._scheduleRefresh("windows");
            return;
        }
        if (ev.KeyboardLayoutsChanged !== undefined) {
            const layouts = ev.KeyboardLayoutsChanged?.keyboard_layouts;
            if (layouts) {
                const names = layouts.names ?? [];
                const idx = layouts.current_idx ?? 0;
                const current = names[idx] ?? "";
                root._keyboard = Object.assign({}, root._keyboard, {
                    layout: names.join(","),
                    activeKeymap: current || Tr.trCtx("Unknown", "keyboard layout"),
                    activeKeymapShort: current ? current.slice(0, 2).toLowerCase() : "??",
                    main: true
                });
                return;
            }
            root._scheduleRefresh("kb");
            return;
        }
        if (ev.KeyboardLayoutSwitched !== undefined) {
            root._scheduleRefresh("kb");
            return;
        }
        if (ev.ConfigLoaded !== undefined) {
            root.configReloaded();
            root._refreshAll();
            return;
        }
        // Ignore unknown events to avoid refresh storms.
    }

    // --- Snapshot fetchers ------------------------------------------------
    Process {
        id: outputsProc
        command: [root.niriBin, "msg", "-j", "outputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    // niri outputs is an object keyed by output name
                    const names = Object.keys(data || {});
                    root._monitors = names.map(name => root._mkMonitor(name, data[name]));
                    // re-link workspaces to monitors
                    root._workspaces = root._workspaces.map(w => {
                        const mon = root._monitors.find(m => m.name === w.output) ?? null;
                        return Object.assign({}, w, {
                            monitor: mon,
                            toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.id === w.id) }
                        });
                    });
                    root._updateFocused();
                } catch (e) {
                    console.warn("Hypr(niri): failed to parse outputs:", e);
                }
            }
        }
    }

    Process {
        id: workspacesProc
        command: [root.niriBin, "msg", "-j", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    const list = Array.isArray(data) ? data : [];
                    // Sort by output then idx for stable order
                    list.sort((a, b) => {
                        const ao = a.output ?? "";
                        const bo = b.output ?? "";
                        if (ao !== bo) return ao < bo ? -1 : 1;
                        return (a.idx ?? a.id) - (b.idx ?? b.id);
                    });
                    root._workspaces = list.map(w => root._mkWorkspace(w));
                    // re-link toplevels workspace refs
                    root._toplevels = root._toplevels.map(t => {
                        const wsNiriId = t.workspace?.niriId ?? -1;
                        const ws = root._workspaces.find(w => w.niriId === wsNiriId) ?? root._workspaces.find(w => w.id === (t.workspace?.id ?? -1)) ?? null;
                        return Object.assign({}, t, {
                            workspace: ws ? { id: ws.id, niriId: ws.niriId, name: ws.name, idx: ws.idx } : t.workspace,
                            monitor: ws?.monitor ?? t.monitor
                        });
                    });
                    // refresh workspace toplevel lists
                    root._workspaces = root._workspaces.map(w => Object.assign({}, w, {
                        toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId) },
                        lastIpcObject: Object.assign({}, w.lastIpcObject, {
                            windows: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId).length
                        })
                    }));
                    // refresh monitor active workspace refs
                    root._monitors = root._monitors.map(m => {
                        const activeWs = root._workspaces.find(w => w.output === m.name && w.isActive) ?? root._workspaces.find(w => w.output === m.name) ?? null;
                        const focusedWs = root._workspaces.find(w => w.output === m.name && w.isFocused) ?? activeWs;
                        return Object.assign({}, m, {
                            focused: !!focusedWs?.isFocused,
                            activeWorkspace: activeWs ? {
                                id: activeWs.id,
                                name: activeWs.name,
                                toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === activeWs.niriId) }
                            } : null
                        });
                    });
                    root._updateFocused();
                } catch (e) {
                    console.warn("Hypr(niri): failed to parse workspaces:", e);
                }
            }
        }
    }

    Process {
        id: windowsProc
        command: [root.niriBin, "msg", "-j", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    const list = Array.isArray(data) ? data : [];
                    root._toplevels = list.map(win => root._mkToplevel(win));
                    // update workspace window counts
                    root._workspaces = root._workspaces.map(w => Object.assign({}, w, {
                        toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId) },
                        lastIpcObject: Object.assign({}, w.lastIpcObject, {
                            windows: root._toplevels.filter(t => t.workspace && t.workspace.niriId === w.niriId).length
                        })
                    }));
                    // update monitor active workspace toplevel refs
                    root._monitors = root._monitors.map(m => {
                        const activeWs = root._workspaces.find(w => w.output === m.name && w.isActive) ?? root._workspaces.find(w => w.output === m.name) ?? null;
                        return Object.assign({}, m, {
                            activeWorkspace: activeWs ? {
                                id: activeWs.id,
                                name: activeWs.name,
                                toplevels: { values: root._toplevels.filter(t => t.workspace && t.workspace.niriId === activeWs.niriId) }
                            } : m.activeWorkspace
                        });
                    });
                    root._updateFocused();
                } catch (e) {
                    console.warn("Hypr(niri): failed to parse windows:", e);
                }
            }
        }
    }

    Process {
        id: kbLayoutsProc
        command: [root.niriBin, "msg", "-j", "keyboard-layouts"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    // Shape: { names: ["English (US)", "Russian"], current_idx: 0 }
                    const names = data?.names ?? [];
                    const idx = data?.current_idx ?? 0;
                    const current = names[idx] ?? "";
                    // niri doesn't expose caps/num lock state via this command; keep previous
                    root._keyboard = Object.assign({}, root._keyboard, {
                        layout: names.join(","),
                        activeKeymap: current || Tr.trCtx("Unknown", "keyboard layout"),
                        activeKeymapShort: current ? current.slice(0, 2).toLowerCase() : "??",
                        main: true
                    });
                } catch (e) {
                    // ignore
                }
            }
        }
    }

    // --- Extras stub (replaces HyprExtras) --------------------------------
    QtObject {
        id: extras

        // Minimal options stub used by picker (border size / rounding)
        property var options: ({
            "general:border_size": 2,
            "decoration:rounding": 12
        })

        property var devices: ({
            keyboards: [root._keyboard]
        })

        function refreshDevices(): void {
            kbLayoutsProc.running = true;
        }

        function refreshOptions(): void {
            // no-op on niri
        }

        function message(msg: string): void {
            // no-op; hyprctl-specific
        }

        function batchMessage(messages: list<string>): void {
            // no-op; hyprctl-specific
        }

        function applyOptions(opts: var): void {
            // no-op on niri
        }
    }

    // --- IPC handlers (keep names where sensible) -------------------------
    IpcHandler {
        function refreshDevices(): void {
            extras.refreshDevices();
        }

        function cycleSpecialWorkspace(direction: string): void {
            // no-op on niri
        }

        function listSpecialWorkspaces(): string {
            return "";
        }

        target: "hypr"
    }

    Component.onCompleted: root._refreshAll()
}
