import QtQuick

// DMS assigns one trigger per launcher. Ask Process Runner for the same
// snapshot and actions so using both triggers costs a single ps poll.
Item {
    id: root

    readonly property string pluginId: "memoryRunner"
    property var pluginService: null
    readonly property var runner: pluginService?.pluginInstances?.processRunner ?? null
    signal itemsChanged

    Connections {
        target: root.runner
        function onItemsChanged() {
            root.itemsChanged();
            root.pluginService.requestLauncherUpdate(root.pluginId);
        }
    }

    function getItems(query) {
        // On a cold start the user may have typed mem before using kill.
        const source = runner || pluginService?.ensureLauncherInstance?.("processRunner");
        if (typeof source?.getMemoryItems !== "function")
            return [{
                id: "mem:unavailable",
                name: "Memory Runner needs Process Runner",
                comment: "Update and enable Process Runner under Settings → Plugins.",
                icon: "material:info",
                action: "noop"
            }];
        return source.getMemoryItems(query, pluginService.loadPluginData(pluginId, "maxResults", 15));
    }

    function executeItem(item) {
        if (item?.action !== "noop")
            runner?.executeItem(item);
    }

    function getContextMenuActions(item) {
        return runner?.getContextMenuActions(item) ?? [];
    }
}
