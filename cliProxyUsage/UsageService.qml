pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "usage.js" as Usage

// Share the poll and account selection across monitors.
Singleton {
    id: root

    property int consumers: 0
    property string server
    property string keyFile
    property int refreshMinutes: 2
    property bool showRemaining: true
    property bool showPacing: true
    property string error: ""
    property bool denied: false
    property real lastAttempt: 0
    property real checked: 0
    property real now: Date.now()
    property var accounts: []
    property string selectedId: ""
    readonly property var selected: Usage.current(accounts, selectedId, now)
    readonly property var primary: Usage.primary(selected, now)
    readonly property bool busy: request.running

    function settings(key, fallback) {
        return PluginService.loadPluginData("cliProxyUsage", key, fallback);
    }

    function configure() {
        const url = settings("server", Usage.defaultServer).trim();
        const path = settings("keyFile", Usage.defaultKeyFile).trim();
        refreshMinutes = Math.max(1, Math.min(15, Number(settings("refreshMinutes", 2)) || 2));
        showRemaining = settings("showRemaining", true) !== false;
        showPacing = settings("showPacing", true) !== false;
        if (server === url && keyFile === path)
            return;
        server = url;
        keyFile = path;
        accounts = [];
        checked = 0;
        lastAttempt = 0;
        denied = false;
        error = "";
        selectedId = "";
        if (consumers)
            Qt.callLater(refresh);
    }

    Component.onCompleted: configure()
    Connections {
        target: PluginService
        function onPluginDataChanged(pluginId) {
            if (pluginId === "cliProxyUsage")
                root.configure();
        }
    }

    function refresh() {
        if (request.running || !consumers)
            return;
        lastAttempt = Date.now();
        denied = false;
        request.command = ["bash", Paths.strip(Qt.resolvedUrl("./read-usage.sh")), server, keyFile];
        request.running = true;
    }

    Process {
        id: request
        onExited: {
            if (!root.lastAttempt)
                Qt.callLater(root.refresh);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (request.command[2] !== root.server || request.command[3] !== root.keyFile)
                    return;
                root.now = Date.now();
                try {
                    const data = JSON.parse(text);
                    if (data.error) {
                        root.error = data.error;
                        root.denied = !!data.denied;
                        return;
                    }
                    root.accounts = data.accounts.map(Usage.account);
                    if (!root.accounts.some(a => a.id === root.selectedId))
                        root.selectedId = "";
                    root.error = "";
                    root.checked = root.now;
                } catch (e) {
                    root.error = "Could not read CLIProxyAPI usage.";
                }
            }
        }
    }

    Timer {
        interval: 15000
        repeat: true
        running: root.consumers > 0
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now();
            // Retrying a rejected password can lock out other clients.
            if (!root.denied && root.now - root.lastAttempt >= root.refreshMinutes * 60000)
                root.refresh();
        }
    }
}
