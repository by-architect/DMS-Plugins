import QtQuick
import QtTest
import ".."

TestCase {
    name: "LinkPreviews"

    QtObject {
        id: manager

        property bool isConnected: true
        property var calls: []
        function sendRequest(method, params, reply) {
            calls.push({ method: method, url: params.url, reply: reply });
        }
    }
    LinkPreviews {
        id: previews
        link: manager
    }

    function init() {
        manager.calls = [];
        manager.isConnected = true;
        previews.entries = ({});
        previews.pending = ({});
        previews.enabled = true;
    }

    function test_repeated_urls_share_work_and_replies_stay_with_their_url() {
        const a = "https://a.example";
        const b = "https://b.example";
        previews.load(a);
        previews.load(a);
        previews.load(b);
        compare(manager.calls.length, 2);
        compare(manager.calls[0].method, "chat.linkPreview");
        compare(manager.calls[0].url, a);
        manager.calls[1].reply({ result: { title: "Second" } });
        manager.calls[0].reply({ error: "unavailable" });
        compare(previews.entries[b].card.title, "Second");
        compare(previews.entries[a].card, null);
        previews.load(a);
        previews.load(b);
        compare(manager.calls.length, 2);
    }

    function test_setting_and_connection() {
        const url = "https://example.org";
        manager.isConnected = false;
        previews.load(url);
        compare(manager.calls.length, 0);
        manager.isConnected = true;
        previews.load(url);
        previews.enabled = false;
        previews.load(url);
        compare(manager.calls.length, 1);
        previews.enabled = true;
        previews.load(url);
        manager.calls[0].reply({ result: { title: "Late reply" } });
        verify(!previews.entries[url]);
        previews.load(url);
        compare(manager.calls.length, 2);
        manager.calls[1].reply({ result: { title: "Fresh reply" } });
        compare(previews.entries[url].card.title, "Fresh reply");
        previews.enabled = false;
        verify(!previews.entries[url]);
    }

    function test_expired_and_old_entries_are_replaced() {
        for (let i = 0; i < 129; ++i) {
            previews.load("https://example.org/" + i);
            manager.calls[i].reply({ result: { title: String(i) } });
        }
        compare(Object.keys(previews.entries).length, 128);
        verify(!previews.entries["https://example.org/0"]);
        const url = "https://example.org/1";
        previews.entries[url].until = Date.now() - 1;
        previews.load(url);
        compare(manager.calls.length, 130);
        manager.calls[129].reply({ result: null });
        compare(previews.entries[url].card, null);
        compare(Object.keys(previews.entries).length, 128);
    }
}
