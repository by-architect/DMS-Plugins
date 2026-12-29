.pragma library

// What the window shows, worked out from the engine's task list: which
// tasks, in what order and how far in, what a search finds, and the short
// words for when something happened.

// For matching: case, accents and the Turkish dotted/dotless i do not
// matter, so "istanbul" finds "İstanbul" and "cay" finds "çay".
function fold(s) {
    let t = String(s || "");
    try {
        t = t.normalize("NFD");
    } catch (e) {}
    return t.replace(/[̀-ͯ]/g, "").toLowerCase().replace(/ı/g, "i");
}

// Build the word list once per keystroke, before looking through the tasks.
function _words(query) {
    return fold(query).split(/\s+/).filter(Boolean);
}

// Every word of the query somewhere in the task's title or notes.
function matches(task, query) {
    const words = Array.isArray(query) ? query : _words(query);
    const hay = fold(task.summary + "\n" + task.description);
    return words.every(w => hay.indexOf(w) >= 0);
}

// Keep the cycle stable as the draft changes. The empty name means All.
function tagFilters(tasks) {
    const tags = new Set();
    for (const task of tasks) {
        for (const tag of task.tags || [])
            tags.add(tag);
    }
    return [""].concat(Array.from(tags).sort((a, b) => a.localeCompare(b)));
}

// Open tasks always; done ones for keepDoneHours after they were done (-1:
// always, 0: never), and any marked in this sitting -- `keep` holds their
// uids -- so one does not vanish from under the key that just marked it.
function isVisible(task, nowMs, keepDoneHours, keep) {
    if (!task.completed)
        return true;
    if (keep && keep[task.uid])
        return true;
    if (keepDoneHours < 0)
        return true;
    if (keepDoneHours === 0)
        return false;
    const at = task.completedAt || task.modified || 0;
    return at > 0 && nowMs - at < keepDoneHours * 3600000;
}

function _compare(a, b) {
    return (a.created || 0) - (b.created || 0) || String(a.summary).localeCompare(String(b.summary)) || (a.uid < b.uid ? -1 : a.uid > b.uid ? 1 : 0);
}

// Reading order, top to bottom: oldest first, so the newest sits right
// above the field it was typed into. A subtask follows its parent, a step
// further in (depth, at most 3); one whose parent is not shown stands alone.
function order(tasks) {
    const shown = {};
    for (const t of tasks)
        shown[t.uid] = true;
    const kids = {};
    const roots = [];
    for (const t of tasks) {
        if (t.parent && t.parent !== t.uid && shown[t.parent])
            (kids[t.parent] = kids[t.parent] || []).push(t);
        else
            roots.push(t);
    }
    const out = [];
    const seen = {};
    const walk = (t, depth) => {
        if (seen[t.uid])
            return;
        seen[t.uid] = true;
        out.push(Object.assign({}, t, {
            depth: Math.min(depth, 3)
        }));
        (kids[t.uid] || []).sort(_compare).forEach(k => walk(k, depth + 1));
    };
    roots.sort(_compare).forEach(t => walk(t, 0));
    // Parents that are each other's children reach no root at all.
    tasks.filter(t => !seen[t.uid]).sort(_compare).forEach(t => walk(t, 0));
    return out;
}

// The rows for a bottom-to-top list: index 0 is the newest, the one right
// above the field. The explicit open-only filter applies even to searches
// and to tasks marked done while the window was open.
function rows(tasks, opts) {
    const words = _words(opts.query);
    const shown = (tasks || []).filter(t => {
        if (opts.hideCompleted && t.completed)
            return false;
        if (opts.tag && (t.tags || []).indexOf(opts.tag) < 0)
            return false;
        return words.length ? matches(t, words) : isVisible(t, opts.nowMs, opts.keepDoneHours, opts.keep);
    });
    return order(shown).reverse();
}

// Take the sentence back off a link: a full stop after it, or a closing
// bracket it did not open itself.
function _trimLink(url) {
    let out = url;
    for (;;) {
        const last = out.slice(-1);
        const open = last === ")" ? "(" : last === "]" ? "[" : "";
        if (/[.,;:!?]/.test(last) || (open && out.split(last).length > out.split(open).length))
            out = out.slice(0, -1);
        else
            return out;
    }
}

// The web links in a text, in order: { start, end, url }. Only http and
// https are ever opened; "www." without either is taken as https.
function links(text) {
    const pattern = /\b(?:https?:\/\/|www\.)[^\s<>"']+/gi;
    const s = String(text || "");
    const out = [];
    let m;
    while ((m = pattern.exec(s)) !== null) {
        const shown = _trimLink(m[0]);
        const web = /^www\./i.test(shown);
        if (!/^(?:https?:\/\/|www\.)[^\/?#.]/i.test(shown))
            continue;
        out.push({
            start: m.index,
            end: m.index + shown.length,
            url: web ? "https://" + shown : shown
        });
    }
    return out;
}

// A task can come from a list somebody else writes to. Only a whole web
// address may leave the plugin, including when it came from the URL field.
function isWebUrl(url) {
    return /^https?:\/\/(?![\/?#.])[^\s<>"'\x00-\x1f\x7f]+$/i.test(url);
}

// Split before decoding. Mail tasks can have a slash inside either id.
// A user profile or a malformed link keeps its usual browser behavior.
function matrixTarget(url) {
    const match = /^https?:\/\/(?:matrix\.to\/#\/|app\.element\.io\/#\/room\/)([^/?]+)(?:\/([^/?]+))?\/?(?:\?[^#]*)?$/i.exec(url);
    if (!match)
        return null;
    try {
        const room = decodeURIComponent(match[1]);
        const messageId = match[2] ? decodeURIComponent(match[2]) : "";
        if (!/^(![^:]+(?::.+)?|#[^:]+:.+)$/.test(room) || (messageId && !/^\$.+/.test(messageId)))
            return null;
        if (/[\s\x00-\x1f\x7f\\<>"']/.test(room + messageId))
            return null;
        return {room, messageId};
    } catch (e) {
        return null;
    }
}

// Mail tasks put the message link in URL and the email itself in the notes.
// An address in the email is still clickable in its own right.
function firstLink(task) {
    if (isWebUrl(task.url))
        return task.url;
    const found = links(task.summary + "\n" + (task.description || ""));
    return found.length ? found[0].url : "";
}

// The text as markup with its links clickable, everything else escaped. A
// link's href is its number in links(), so no address has to survive markup.
function linkMarkup(text, found) {
    const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/ (?= )/g, "&nbsp;").replace(/\n /g, "\n&nbsp;").replace(/\n/g, "<br>");
    const s = String(text || "");
    let out = "";
    let at = 0;
    found.forEach((l, i) => {
        out += esc(s.slice(at, l.start)) + "<a href=\"" + i + "\">" + esc(s.slice(l.start, l.end)) + "</a>";
        at = l.end;
    });
    return out + esc(s.slice(at));
}

// "now", "5m", "3h", "2d", "3w", then the date.
function age(ms, nowMs) {
    if (!ms)
        return "";
    const s = Math.max(0, (nowMs - ms) / 1000);
    if (s < 60)
        return "now";
    if (s < 3600)
        return Math.floor(s / 60) + "m";
    if (s < 86400)
        return Math.floor(s / 3600) + "h";
    if (s < 86400 * 7)
        return Math.floor(s / 86400) + "d";
    if (s < 86400 * 7 * 5)
        return Math.floor(s / (86400 * 7)) + "w";
    const d = new Date(ms);
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    return d.getDate() + " " + months[d.getMonth()] + (d.getFullYear() !== new Date(nowMs).getFullYear() ? " " + d.getFullYear() : "");
}

function _ago(ms, nowMs) {
    const s = Math.max(0, (nowMs - ms) / 1000);
    if (s < 60)
        return "just now";
    if (s < 3600)
        return Math.floor(s / 60) + " min ago";
    if (s < 86400)
        return Math.floor(s / 3600) + " h ago";
    return Math.floor(s / 86400) + " d ago";
}

// One line on how the list stands with the server, and whether it is bad
// news: { text, error }.
function syncLine(status, configured, nowMs) {
    const waiting = status.waiting > 0 ? status.waiting + (status.waiting === 1 ? " change" : " changes") + " waiting to be sent" : "";
    const failed = status.failed > 0 ? status.failed + " refused by the server" : "";
    if (!configured)
        return {
            text: "Kept here only — set up Nextcloud under Settings → Plugins → Quick Notes" + (waiting ? " · " + waiting : ""),
            error: false
        };
    if (status.running)
        return {
            text: "Syncing…",
            error: false
        };
    if (status.lastError)
        return {
            text: status.lastError + (waiting ? " · " + waiting : ""),
            error: true
        };
    const parts = [];
    if (waiting)
        parts.push(waiting);
    if (failed)
        parts.push(failed);
    if (parts.length === 0)
        parts.push(status.lastSyncMs ? "Synced " + _ago(status.lastSyncMs, nowMs) : "Not synced yet");
    return {
        text: parts.join(" · "),
        error: failed !== ""
    };
}
