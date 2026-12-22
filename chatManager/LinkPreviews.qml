import QtQuick

// Shared by both chat surfaces. Only the URL being looked up is sent to the
// manager. Cache replies in memory, including brief misses, across scrolling.
QtObject {
    id: root

    required property var link
    property bool enabled: true
    property var entries: ({})
    property var pending: ({})

    onEnabledChanged: {
        if (!enabled) {
            entries = ({});
            pending = ({});
        }
    }

    function load(url) {
        if (!url || !enabled || !link.isConnected || pending[url] || entries[url]?.until > Date.now())
            return;
        const requests = pending;
        requests[url] = true;
        link.sendRequest("chat.linkPreview", { url: url }, response => {
            // The setting can be switched off and back on during a request.
            if (requests !== root.pending)
                return;
            delete requests[url];
            const card = response.result || null;
            const next = Object.assign({}, root.entries);
            delete next[url];
            const keys = Object.keys(next);
            if (keys.length >= 128)
                delete next[keys[0]];
            next[url] = { card: card, until: Date.now() + (card ? 1800000 : 60000) };
            root.entries = next;
        });
    }
}
