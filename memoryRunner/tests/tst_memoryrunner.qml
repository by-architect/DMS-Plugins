import QtQuick
import QtTest
import ".."

TestCase {
    name: "MemoryRunner"

    QtObject {
        id: processes
        signal itemsChanged
        property var lastAction: null
        function getMemoryItems(query, limit) {
            return [{name: query, count: limit, action: "primary"}];
        }
        function executeItem(item) { lastAction = item; }
        function getContextMenuActions(item) { return [{text: "Copy " + item.name}]; }
    }
    QtObject {
        id: service
        property var pluginInstances: ({})
        property bool enabled: true
        property string updated: ""
        function ensureLauncherInstance(id) {
            if (id !== "processRunner" || !enabled)
                return null;
            pluginInstances = {processRunner: processes};
            return processes;
        }
        function loadPluginData(id, key, fallback) {
            return id === "memoryRunner" && key === "maxResults" ? 7 : fallback;
        }
        function requestLauncherUpdate(id) { updated = id; }
    }
    MemoryRunnerLauncher {
        id: launcher
        pluginService: service
    }

    function test_shared_process_list() {
        const row = launcher.getItems("browser")[0];
        compare(row.name, "browser");
        compare(row.count, 7);
        compare(launcher.getContextMenuActions(row)[0].text, "Copy browser");
        launcher.executeItem(row);
        compare(processes.lastAction, row);
        processes.itemsChanged();
        compare(service.updated, "memoryRunner");

        service.enabled = false;
        service.pluginInstances = ({});
        const missing = launcher.getItems("")[0];
        compare(missing.action, "noop");
        compare(launcher.getContextMenuActions(missing).length, 0);
        launcher.executeItem(missing);
        compare(processes.lastAction, row);
    }
}
