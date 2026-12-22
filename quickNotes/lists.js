.pragma library
.import "sync.js" as Sync
.import "dav.js" as Dav

// Each visited collection keeps its own tasks, queue and requests. Moving
// the view cannot retarget a pending write or a reply already on its way.
function createManager(env) {
    const manager = {};
    let account = {};
    let home = "";
    let lists = [];
    let others = {};
    let refreshing = false;
    let refreshRequested = false;
    let listError = null;

    function sameServer(url) {
        const origin = Dav.origin(Dav.startUrls(account.server)[0]);
        return origin && Dav.origin(url) === origin;
    }

    function remember(homeUrl, found) {
        home = sameServer(homeUrl) ? homeUrl : "";
        lists = found.filter(l => l && sameServer(l.url) && (l.name || l.slug));
        lists.sort((a, b) => (a.name || a.slug).localeCompare(b.name || b.slug) || a.url.localeCompare(b.url));
        refreshRequested = false;
        listError = null;
    }

    function makeEngine() {
        const engine = Sync.createEngine({
            request: env.request,
            now: env.now,
            changed: env.changed,
            discovered: (url, found) => {
                if (engine === main)
                    remember(url, found);
            },
            finished: (kind, err) => {
                if (engine !== main && !Object.values(others).includes(engine))
                    return;
                if (err || engine === manager.current)
                    env.finished(kind, err);
                if (!err && kind === "sync" && engine === manager.current && (refreshRequested || !lists.length || listError?.kind === "retry"))
                    refreshLists();
            }
        });
        return engine;
    }

    let main = makeEngine();
    manager.current = main;

    function refreshLists() {
        if (refreshing || (!home && !main.status().listUrl))
            return;
        refreshing = true;
        refreshRequested = false;
        const currentAccount = others;
        main.readLists(home, (err, found) => {
            if (others !== currentAccount)
                return;
            refreshing = false;
            if (!err)
                remember(home, found);
            else {
                listError = err;
                env.finished("lists", err);
            }
            env.changed();
        });
    }

    function configureList(engine, url, title) {
        engine.configure({
            server: url,
            user: account.user,
            password: account.password,
            listName: Dav.lastSegment(url),
            listUrl: url,
            listTitle: title
        });
    }

    manager.configure = function (settings) {
        const previous = Sync.accountKey(account);
        const changed = previous !== Sync.accountKey(settings);
        const sameAccount = previous === Sync.accountKey(Object.assign({}, settings, { listName: account.listName }));
        account = settings;
        let target = null;
        if (changed) {
            if (!sameAccount) {
                others = {};
                remember("", []);
                refreshing = false;
            } else {
                // Changing the starting list in Settings must keep each
                // visited list's unsent changes with its original address.
                const url = main.status().listUrl;
                if (url)
                    others[url] = main;
                const start = Dav.startUrls(settings.server)[0];
                target = lists.find(l => Dav.samePath(l.url, start)) || Sync.matchList(lists, settings.listName);
                if (target && others[target.url]) {
                    main = others[target.url];
                    delete others[target.url];
                } else if (url) {
                    main = makeEngine();
                }
            }
            manager.current = main;
        }
        main.configure(target ? Object.assign({}, settings, { listUrl: target.url, listTitle: target.name || target.slug }) : settings);
        for (const url in others)
            configureList(others[url], url, others[url].status().listTitle);
        if (changed)
            env.changed();
    };

    // The original single-list cache remains the default list. Extra
    // collections are cached by address, since names can change or repeat.
    manager.restore = function (saved, settings) {
        if (saved && saved.version === 1) {
            main.restore(saved);
            const previous = Object.assign({}, settings, { listName: saved.startingList || settings.listName });
            if (saved.accountKey === Sync.accountKey(previous)) {
                account = previous;
                remember(saved.calendarHome, Array.isArray(saved.lists) ? saved.lists : []);
                for (const url in saved.otherLists || {}) {
                    const state = saved.otherLists[url];
                    if (!sameServer(url) || !state || state.listUrl !== url || Dav.samePath(url, saved.listUrl))
                        continue;
                    others[url] = makeEngine();
                    others[url].restore(state);
                }
            }
        }
        manager.configure(settings);
    };

    manager.snapshot = function () {
        const saved = main.snapshot();
        saved.startingList = account.listName;
        saved.calendarHome = home;
        saved.lists = lists.slice();
        saved.otherLists = {};
        for (const url in others)
            saved.otherLists[url] = others[url].snapshot();
        return saved;
    };

    function indexOf(url) {
        return lists.findIndex(l => Dav.samePath(l.url, url));
    }

    manager.step = function (delta) {
        const index = indexOf(manager.current.status().listUrl);
        if (!lists.length || (lists.length === 1 && index === 0))
            return false;
        const next = index < 0 ? (delta > 0 ? 0 : lists.length - 1) : (index + delta + lists.length) % lists.length;
        const list = lists[next];
        if (Dav.samePath(list.url, main.status().listUrl)) {
            manager.current = main;
        } else {
            if (!others[list.url]) {
                others[list.url] = makeEngine();
                configureList(others[list.url], list.url, list.name || list.slug);
            }
            manager.current = others[list.url];
        }
        env.changed();
        return true;
    };

    function engines() {
        return [main].concat(Object.values(others));
    }

    // A successful read of the active list must not cancel a scheduled
    // retry of an unsent change on another list.
    manager.hasPendingRetry = function () {
        return engines().some(engine => {
            const s = engine.status();
            return s.waiting > 0 && s.lastErrorKind === "retry";
        });
    };

    manager.status = function () {
        const status = manager.current.status();
        status.listCount = lists.length;
        status.listIndex = indexOf(status.listUrl);
        if (!status.running && refreshing)
            status.running = "lists";
        if (listError && !status.lastError) {
            status.lastError = listError.message;
            status.lastErrorKind = listError.kind;
        }
        // The retry and undo timers must still run after switching away.
        for (const engine of engines()) {
            if (engine === manager.current)
                continue;
            const other = engine.status();
            status.waiting += other.waiting;
            status.failed += other.failed;
            if (other.nextDueMs && (!status.nextDueMs || other.nextDueMs < status.nextDueMs))
                status.nextDueMs = other.nextDueMs;
        }
        return status;
    };

    manager.push = function () {
        for (const engine of engines()) {
            if (engine.status().waiting)
                engine.push();
        }
    };

    manager.sync = function (manual) {
        if (manual)
            refreshRequested = true;
        manager.current.sync(manual);
        for (const engine of engines()) {
            if (engine === manager.current)
                continue;
            const status = engine.status();
            if (manual && status.failed)
                engine.sync(true);
            else if (status.waiting)
                engine.push();
        }
    };

    return manager;
}
