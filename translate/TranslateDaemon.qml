import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins

// Owns the translator, the window and the IPC surface. Bind
// `dms ipc call translate toggle` to a key to open the window.
PluginComponent {
    id: root

    property var popoutService: null
    property bool open: false

    TranslateEngine {
        id: engineObj

        first: root.pluginData.first || "tr"
        second: root.pluginData.second || "en"
        service: root.pluginData.service || "auto"
    }

    // Through the shell's own clipboard -- or, with its backend not there,
    // Qt's.
    function copy(text) {
        if (!DMSService.isConnected) {
            Quickshell.clipboardText = text;
            return;
        }
        DMSService.sendRequest("clipboard.copy", {
            "text": text
        }, response => {
            if (response && response.error)
                Quickshell.clipboardText = text;
        });
    }

    LazyLoader {
        active: true

        TranslateWindow {
            engine: engineObj
            open: root.open
            onCloseRequested: root.open = false
            onCopyRequested: text => root.copy(text)
        }
    }

    IpcHandler {
        target: "translate"

        function open(): string {
            root.open = true;
            return "OPEN";
        }

        function close(): string {
            root.open = false;
            return "CLOSED";
        }

        function toggle(): string {
            root.open = !root.open;
            return root.open ? "OPEN" : "CLOSED";
        }
    }
}
