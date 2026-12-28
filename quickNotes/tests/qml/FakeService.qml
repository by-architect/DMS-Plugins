import QtQuick
import "sync.js" as Sync
import "lists.js" as Lists
import "ical.js" as ICal

// What QuickNotesCard needs of QuickNotesService, over the real sync engine
// with no network: everything done here stays in its queue. seed() puts back
// four tasks as if just read from the server -- alpha, beta and gamma (with
// notes), oldest first, and "ancient", done a month ago.
Item {
    id: root

    property var tasks: []
    property var status: ({
            running: "",
            listUrl: "",
            listTitle: "main",
            lastSyncMs: 0,
            lastError: "",
            lastErrorKind: "",
            waiting: 0,
            failed: 0,
            nextDueMs: 0
        })
    property bool configured: true
    property int keepDoneHours: 24
    readonly property string listTitle: status.listTitle
    readonly property bool syncing: status.running !== ""
    property int syncs: 0
    property var engine: null
    property var lists: null
    // What copy() was last given, and how many times.
    property string copied: ""
    property int copies: 0
    // What openLink() was given, in order.
    property var opened: []

    function refresh() {
        engine = lists.current;
        tasks = engine.tasks();
        status = lists.status();
    }

    function stepList(delta) {
        return lists.step(delta);
    }

    function seed(loading) {
        syncs = 0;
        copied = "";
        copies = 0;
        opened = [];
        keepDoneHours = 24;
        const now = Date.now();
        const items = {};
        const put = (uid, text, minutesAgo, tags, doneMsAgo) => {
            let ics = ICal.newTodo(uid, text, now - minutesAgo * 60000);
            if (tags)
                ics = ics.replace("END:VTODO", "CATEGORIES:" + tags + "\r\nEND:VTODO");
            if (doneMsAgo)
                ics = ICal.withCompleted(ics, true, now - doneMsAgo);
            items["https://example.invalid/main/" + uid + ".ics"] = {
                etag: '"1"',
                ics: ics
            };
        };
        put("a", "alpha", 30, "Errands,Work");
        put("b", "beta", 20, "Work");
        put("g", "gamma\ng notes", 10, "Home");
        put("x", "ancient", 60 * 24 * 40, "", 30 * 86400000);
        const manager = Lists.createManager({
            request: (req, done) => done({
                    status: 0,
                    error: "offline"
                }),
            now: () => Date.now(),
            changed: () => {
                if (root.lists === manager)
                    root.refresh();
            },
            finished: () => {}
        });
        const account = { server: "https://example.invalid/", listName: "main" };
        manager.restore({
            version: 1,
            accountKey: Sync.accountKey(account),
            lists: loading ? [] : ["work", "main", "school"].map(name => ({name: name, slug: name, url: account.server + name + "/"})),
            listUrl: "https://example.invalid/main/",
            listTitle: "main",
            ctag: "1",
            items: items,
            pending: [],
            seq: 0,
            lastSyncMs: now,
            lastError: "",
            lastErrorKind: ""
        }, account);
        lists = manager;
        refresh();
        if (loading)
            status = Object.assign({}, status, { running: "sync" });
    }

    function add(text) {
        return engine.add(text);
    }

    function setDone(uid, done) {
        engine.setDone(uid, done);
    }

    function edit(uid, text) {
        return engine.edit(uid, text);
    }

    function copy(text) {
        copied = text;
        copies++;
    }

    function openLink(url) {
        opened = opened.concat([url]);
    }

    function remove(uid) {
        return engine.remove(uid);
    }

    function canUndo() {
        return engine.canUndo();
    }

    function undoRemove() {
        return engine.undoRemove();
    }

    function syncNow() {
        syncs++;
    }
}
