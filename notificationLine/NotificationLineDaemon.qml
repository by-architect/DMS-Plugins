pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.Common
import qs.Services
import qs.Modules.Plugins
import "codes.js" as Codes

// Owns the configuration, the expiry clock, the per-screen line stacks, and
// the switch that takes the shipped notification popups off screen.
//
// The plugin is deliberately *not* its own notification server: DMS's
// NotificationService already does the D-Bus work, dedupe, rules and DND.
// This daemon renders a different view of its
// NotificationService.visibleNotifications, so everything a user configures
// under Settings -> Notifications keeps working.
//
// Expiry is the one thing the plugin takes over, because the shell's own
// per-notification timer honours whatever `expire_timeout` the sending app
// asked for -- which is why notifications from different apps vanish at
// wildly different speeds while the ones that pass -1 obey the configured
// timeout. See `ownsTiming` below.
PluginComponent {
    id: root

    // Written into SettingsData.screenPreferences.notifications to make the
    // shell's own popup manager match zero screens. It is a screen name that
    // can never exist, which is the only way DMS lets you say "nowhere" --
    // an empty list means "everywhere".
    readonly property string suppressSentinel: "notificationLine-suppressed"

    function cfgValue(key, fallback) {
        const data = root.pluginData;
        if (!data)
            return fallback;
        const v = data[key];
        return (v === undefined || v === null) ? fallback : v;
    }

    readonly property string position: cfgValue("position", "bottom-right")
    readonly property string monitors: cfgValue("monitors", "all")
    readonly property int maxLines: Math.max(1, Math.min(12, cfgValue("maxLines", 6)))
    readonly property int widthPercent: Math.max(15, Math.min(100, cfgValue("widthPercent", 50)))
    readonly property int fontSize: Math.max(8, Math.min(28, cfgValue("fontSize", 13)))
    readonly property int backgroundOpacity: Math.max(0, Math.min(100, cfgValue("backgroundOpacity", 72)))
    readonly property int lineSpacing: Math.max(0, Math.min(16, cfgValue("lineSpacing", 3)))
    readonly property int marginH: Math.max(0, Math.min(200, cfgValue("marginH", 12)))
    readonly property int marginV: Math.max(0, Math.min(200, cfgValue("marginV", 12)))
    readonly property int expandedMaxLines: Math.max(2, Math.min(20, cfgValue("expandedMaxLines", 8)))
    readonly property int lifetime: Math.max(0, Math.min(300, cfgValue("lifetime", 0)))
    readonly property bool ignoreAppTimeout: cfgValue("ignoreAppTimeout", true)
    readonly property bool showTime: cfgValue("showTime", true)
    readonly property bool showIcon: cfgValue("showIcon", true)
    readonly property bool showAppName: cfgValue("showAppName", true)
    readonly property bool suppressBuiltin: cfgValue("suppressBuiltin", true)
    readonly property bool copyCodes: cfgValue("copyCodes", true)
    readonly property bool copyAnyNumber: cfgValue("copyCodesAnyNumber", false)

    // "focused" mode is resolved when a notification arrives rather than
    // continuously: the compositor's focused output is a poll, not a binding,
    // and a line that hops monitors mid-life would be worse than one that
    // stays where it was raised.
    property string focusedScreenName: ""

    function refreshFocusedScreen() {
        if (root.monitors !== "focused") {
            root.focusedScreenName = "";
            return;
        }
        const s = CompositorService.getFocusedScreen();
        root.focusedScreenName = s ? s.name : "";
    }

    onMonitorsChanged: refreshFocusedScreen()

    // ---- the lines currently on screen -----------------------------------

    // Lines brought back from the notification history after the
    // notifications themselves were cleared -- see recallOne. Plain objects
    // shaped like the shell's notification wrappers, as far as a line reads
    // one, marked `ghost`: the notification they stood for is gone, so they
    // carry no actions and no timer of the shell's.
    property var recalled: []

    onRecalledChanged: syncTracked()

    function visibleList() {
        return NotificationService.visibleNotifications.filter(w => w && w.popup).concat(root.recalled);
    }

    // Leaves the stack, stays in the notification centre -- the same thing
    // swiping a shipped popup away does.
    function retire(w) {
        if (!w)
            return false;
        if (w.ghost) {
            root.recalled = root.recalled.filter(r => r !== w);
            return true;
        }
        w.popup = false;
        return true;
    }

    // Gone for good: out of the notification centre, and for a recalled line
    // out of the history it was recalled from.
    function dismissForGood(w) {
        if (!w)
            return;
        if (w.ghost) {
            NotificationService.removeFromHistory(w.historyId);
            root.retire(w);
            return;
        }
        NotificationService.dismissNotification(w);
    }

    // ---- expiry ----------------------------------------------------------
    //
    // Timing lives here rather than in the line, because the line delegates
    // are rebuilt whenever the stack changes and a per-delegate timer would
    // restart everyone's countdown every time a new notification arrived.

    readonly property bool ownsTiming: root.lifetime > 0 || root.ignoreAppTimeout

    // [{ w, at, holds }] -- `at` is when the line last started counting down,
    // `holds` how many lines (one per screen) are hovering or unfolded it.
    property var tracked: []

    function entryFor(w) {
        for (const e of root.tracked) {
            if (e.w === w)
                return e;
        }
        return null;
    }

    function timeoutFor(w) {
        if (root.lifetime > 0)
            return root.lifetime * 1000;
        if (!w)
            return 0;
        switch (w.urgency) {
        case NotificationUrgency.Low:
            return SettingsData.notificationTimeoutLow;
        case NotificationUrgency.Critical:
            return SettingsData.notificationTimeoutCritical;
        default:
            return SettingsData.notificationTimeoutNormal;
        }
    }

    function syncTracked() {
        const vis = root.visibleList();
        const next = [];
        let added = false;
        for (const w of vis) {
            let e = root.entryFor(w);
            if (!e) {
                e = {
                    "w": w,
                    "at": Date.now(),
                    "holds": 0
                };
                added = true;
                if (root.ownsTiming && w.timer)
                    w.timer.stop();
            }
            next.push(e);
        }
        root.tracked = next;
        if (added && root.ownsTiming)
            Qt.callLater(root.silenceShellTimers);
    }

    // The stop in syncTracked() is not enough on its own. processQueue()
    // starts a new wrapper's timer as the very last step of putting it on
    // screen -- after the visibleNotifications and popups signals that
    // syncTracked() runs from have already fired -- so that stop lands first
    // and is undone a moment later. Left running, the shell's timer retires
    // the line at the app's or the shell's timeout whatever this clock says:
    // hovering and unfolding hold nothing, a longer lifetime is cut short, and
    // app timeouts are not ignored at all. So the stop is repeated once the
    // arrival has finished, and on every reap tick for anything else that
    // starts one again.
    function silenceShellTimers() {
        if (!root.ownsTiming)
            return;
        for (const e of root.tracked) {
            if (e.w && e.w.timer && e.w.timer.running)
                e.w.timer.stop();
        }
    }

    // Called by every line that starts or stops hovering/unfolding. Holds are
    // counted, not set, because with "All monitors" one notification has one
    // line per screen.
    function hold(w, on) {
        if (!w)
            return;
        const e = root.entryFor(w);
        if (on) {
            if (e)
                e.holds++;
            if (!root.ownsTiming && w.timer)
                w.timer.stop();
            return;
        }
        if (e) {
            e.holds = Math.max(0, e.holds - 1);
            if (e.holds > 0)
                return;
            // A released line gets its full time back, the same way the
            // shipped popup restarts its timer on mouse-out.
            e.at = Date.now();
        }
        if (!root.ownsTiming && w.timer)
            w.timer.restart();
    }

    function reap() {
        root.silenceShellTimers();
        const now = Date.now();
        for (const e of root.tracked) {
            if (!e.w || e.holds > 0)
                continue;
            // Under the shell's clock, the shell times its own lines; a
            // recalled one has no timer of the shell's, so it is timed here
            // whoever owns the rest.
            if (!root.ownsTiming && !e.w.ghost)
                continue;
            const ms = root.timeoutFor(e.w);
            // 0 means "never expires" -- critical notifications default to it.
            if (ms > 0 && now - e.at >= ms)
                root.retire(e.w);
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: (root.ownsTiming && root.tracked.length > 0) || root.recalled.length > 0
        onTriggered: root.reap()
    }

    // Handing timing back and forth has to leave the shell's own timers in a
    // sane state, or a notification stranded with a stopped timer never goes
    // away again.
    onOwnsTimingChanged: {
        for (const e of root.tracked) {
            if (!e.w || !e.w.timer)
                continue;
            if (root.ownsTiming) {
                e.w.timer.stop();
                e.at = Date.now();
            } else if (e.holds === 0) {
                e.w.timer.restart();
            }
        }
    }

    function releaseTiming() {
        if (!root.ownsTiming)
            return;
        for (const e of root.tracked) {
            if (e.w && e.w.timer)
                e.w.timer.restart();
        }
        root.tracked = [];
    }

    Connections {
        target: NotificationService

        // Both, and neither is redundant. processQueue() assigns
        // visibleNotifications *before* it sets the new wrapper's `popup`, so
        // the list signal arrives while the arrival still looks invisible --
        // tracking only that would skip every notification on the way in and
        // leave the shell's own timer running it. `popups` is a binding over
        // the popup flags, so it fires on the transition the list signal
        // misses.
        function onPopupsChanged() {
            root.syncTracked();
            root.refreshFocusedScreen();
        }

        function onVisibleNotificationsChanged() {
            root.syncTracked();
        }

        // Every arrival lands in allWrappers, popup or not -- a code that
        // comes in under Do Not Disturb is copied all the same.
        function onAllWrappersChanged() {
            root.copyNewCodes();
        }

        // A duplicate of something already on screen is dropped, and the
        // shell restarts the original's timer instead -- but only a running
        // one, and while this clock owns the line that timer is stopped. So
        // the line's own countdown starts over here, as the shipped popup's
        // would.
        function onNotificationDeduplicated(wrapper) {
            const e = root.entryFor(wrapper);
            if (e && e.holds === 0)
                e.at = Date.now();
        }
    }

    // ---- one-time codes to the clipboard ---------------------------------
    //
    // A login code arrives as a notification -- an SMS through KDE Connect, a
    // mail, an authenticator -- and is wanted in a browser a moment later. So
    // the code is put on the clipboard as it arrives (see codes.js for what
    // counts as one), ready to paste.
    //
    // Only notifications that arrive while this runs: the server numbers them
    // upwards, and everything up to the newest number seen is done with. That
    // leaves out what was there when the plugin loaded, and what a shell
    // reload carried over from before.

    property int newestSeenId: -1
    property string lastCode: ""

    function copyNewCodes() {
        let newest = root.newestSeenId;
        for (const w of NotificationService.allWrappers) {
            const n = w ? w.notification : null;
            const id = n ? n.id : -1;
            if (id <= root.newestSeenId)
                continue;
            newest = Math.max(newest, id);
            if (!root.copyCodes || n.lastGeneration)
                continue;
            const code = Codes.find(w.summary, w.body, root.copyAnyNumber);
            if (code)
                root.copyCode(code, w.appName);
        }
        root.newestSeenId = newest;
    }

    function copyCode(code, appName) {
        Quickshell.execDetached([Proc.dmsBin, "cl", "copy", code]);
        root.lastCode = code;
        ToastService.showInfo(I18n.tr("Code %1 copied").arg(code), appName || "");
    }

    function skipExistingCodes() {
        let newest = -1;
        for (const w of NotificationService.allWrappers) {
            if (w && w.notification)
                newest = Math.max(newest, w.notification.id);
        }
        root.newestSeenId = newest;
    }

    // ---- one-at-a-time actions, for keybinds -----------------------------

    function dismissNewest() {
        const list = root.visibleList();
        return root.retire(list[list.length - 1]);
    }

    // The oldest line *drawn*. Past "Lines on screen" the oldest notifications
    // are held back rather than shown, and retiring one of those would change
    // nothing anybody can see.
    function dismissOldest() {
        const list = root.visibleList();
        return root.retire(list[Math.max(0, list.length - root.maxLines)]);
    }

    // Puts the most recent notification that is not currently a line back on
    // the stack. Pressing it repeatedly walks backwards through the
    // notification centre -- and on into the notification history, which is
    // what is left after "clear all": that empties the centre, and recall used
    // to find nothing at all to bring back.
    function recallOne() {
        const shown = root.visibleList();
        const live = NotificationService.notifications;

        let wrapper = null;
        for (let i = live.length - 1; i >= 0; i--) {
            const w = live[i];
            if (w && shown.indexOf(w) === -1) {
                wrapper = w;
                break;
            }
        }

        // The newest history entry that is neither still a live notification
        // nor already recalled.
        const liveKeys = {};
        for (const w of live) {
            if (w && w.notification)
                liveKeys[w.notification.id + "|" + w.time.getTime()] = true;
        }
        const recalledIds = {};
        for (const r of root.recalled)
            recalledIds[r.historyId] = true;
        let entry = null;
        for (const item of NotificationService.historyList || []) {
            if (!item || recalledIds[item.id] || liveKeys[item.sourceNotificationId + "|" + item.timestamp])
                continue;
            entry = item;
            break;
        }

        if (wrapper && (!entry || wrapper.time.getTime() >= entry.timestamp))
            return root.recallWrapper(wrapper);
        if (entry)
            return root.recallEntry(entry);
        return null;
    }

    function recallWrapper(w) {
        w.popup = true;
        if (NotificationService.visibleNotifications.indexOf(w) === -1)
            NotificationService.visibleNotifications = [...NotificationService.visibleNotifications, w];
        root.syncTracked();
        // Under the shell's clock nothing else would start this one's timer --
        // processQueue() only times notifications on their way in -- so a
        // recalled line would stay up until dismissed.
        if (!root.ownsTiming && w.timer && w.timer.interval > 0)
            w.timer.restart();
        return w;
    }

    function recallEntry(item) {
        const ghost = {
            "ghost": true,
            "historyId": item.id,
            "appName": item.appName || "app",
            "appIcon": item.appIcon || "",
            "summary": item.summary || "",
            "body": item.body || "",
            "htmlBody": item.htmlBody || item.body || "",
            "time": new Date(item.timestamp),
            "urgency": typeof item.urgency === "number" ? item.urgency : NotificationUrgency.Normal,
            "displayImage": NotificationService.notificationImageSource(item.image || "", item.appIcon || ""),
            "hasDisplayImage": NotificationService.notificationHasImage(item.image || ""),
            "fallbackIconName": NotificationService.notificationFallbackIcon(item.image || "", item.appIcon || ""),
            "actions": [],
            "popup": true
        };
        root.recalled = root.recalled.concat([ghost]);
        return ghost;
    }

    // ---- built-in popup suppression -------------------------------------

    property bool suppressionApplied: false

    function screenPrefs() {
        return SettingsData.screenPreferences || ({});
    }

    function setNotificationScreens(value) {
        const next = Object.assign({}, root.screenPrefs());
        next["notifications"] = value;
        SettingsData.set("screenPreferences", next);
    }

    function applySuppression() {
        if (root.suppressionApplied)
            return;
        const current = root.screenPrefs()["notifications"] || ["all"];
        // Never record the sentinel as the "previous" value -- that would make
        // the restore a no-op after a shell reload.
        if (current.length !== 1 || current[0] !== root.suppressSentinel) {
            PluginService.savePluginData(root.pluginId, "_savedScreens", current);
            PluginService.savePluginData(root.pluginId, "_savedFocusedMonitor", SettingsData.notificationFocusedMonitor === true);
        }
        // notificationFocusedMonitor short-circuits the screen filter entirely,
        // so it has to come down with it.
        if (SettingsData.notificationFocusedMonitor)
            SettingsData.set("notificationFocusedMonitor", false);
        root.setNotificationScreens([root.suppressSentinel]);
        root.suppressionApplied = true;
        console.info("notificationLine: shipped notification popups suppressed");
    }

    function releaseSuppression() {
        const current = root.screenPrefs()["notifications"] || [];
        const isSuppressed = current.length === 1 && current[0] === root.suppressSentinel;
        if (!isSuppressed) {
            root.suppressionApplied = false;
            return;
        }
        const saved = PluginService.loadPluginData(root.pluginId, "_savedScreens", ["all"]);
        root.setNotificationScreens((saved && saved.length) ? saved : ["all"]);
        const savedFocused = PluginService.loadPluginData(root.pluginId, "_savedFocusedMonitor", false);
        if (savedFocused === true)
            SettingsData.set("notificationFocusedMonitor", true);
        root.suppressionApplied = false;
        console.info("notificationLine: shipped notification popups restored");
    }

    function syncSuppression() {
        if (root.suppressBuiltin)
            root.applySuppression();
        else
            root.releaseSuppression();
    }

    onSuppressBuiltinChanged: syncSuppression()

    // ---- queue depth -----------------------------------------------------

    // NotificationService lets four popups coexist by default and, past that
    // limit, evicts the oldest on the spot -- no timeout involved, which is
    // why a burst used to collapse to a handful of lines the instant it
    // landed while the survivors kept their configured time.
    //
    // So the shell's limit is deliberately *not* the number of lines drawn.
    // It is raised well clear of it, and the stack does its own trimming: a
    // notification past the visible count is hidden, not killed, and gets its
    // full lifetime like every other.
    readonly property int serviceCap: Math.max(24, root.maxLines * 2)

    // A Binding, so the shell gets its own limit back when the plugin goes.
    // But a Binding only restores when `when` turns false -- destroying one
    // leaves its target exactly where it put it, so after the plugin was
    // disabled the shipped cards came back allowed two dozen deep instead of
    // four, until the shell restarted. `unloading` is what drops it, first
    // thing in onDestruction. On a reload that restore lands before the next
    // generation applies its own value: PluginService destroys the outgoing
    // daemon and only spawns the incoming one from a zero-interval timer,
    // after the deferred destroy has run.
    property bool unloading: false

    Binding {
        target: NotificationService
        property: "maxVisibleNotifications"
        value: root.serviceCap
        when: !root.unloading
        restoreMode: Binding.RestoreBindingOrValue
    }

    Component.onCompleted: {
        syncSuppression();
        syncTracked();
        skipExistingCodes();
        console.info("notificationLine: daemon ready (ipc target 'notificationLine')");
    }

    Component.onDestruction: {
        root.unloading = true;
        releaseTiming();
        releaseSuppression();
    }

    // One stack per screen. Variants instantiates the delegate dynamically,
    // which is what lets its PanelWindow become a real layer surface -- a
    // PanelWindow declared inline in this component never would.
    Variants {
        model: Quickshell.screens

        delegate: NotificationLineWindow {
            host: root
        }
    }

    IpcHandler {
        target: "notificationLine"

        function test(): string {
            NotificationService.sendTestNotification(0);
            return "SENT";
        }

        function clear(): string {
            const n = root.visibleList().length;
            root.recalled = [];
            NotificationService.dismissAllPopups();
            return "CLEARED " + n;
        }

        function clearAll(): string {
            const n = NotificationService.notifications.length;
            // clearAllNotifications() returns early when the centre is empty,
            // which leaves transient lines -- `test` sends one -- on screen.
            root.recalled = [];
            NotificationService.dismissAllPopups();
            NotificationService.clearAllNotifications();
            return "CLEARED " + n;
        }

        function dismiss(): string {
            return root.dismissNewest() ? "DISMISSED" : "EMPTY";
        }

        function dismissOldest(): string {
            return root.dismissOldest() ? "DISMISSED" : "EMPTY";
        }

        function recall(): string {
            const w = root.recallOne();
            return w ? ("RECALLED\t" + w.appName + "\t" + w.summary) : "NOTHING";
        }

        // The code a notification text would give, for checking what counts:
        // dms ipc call notificationLine findCode "Your code is 482913"
        function findCode(text: string): string {
            return Codes.find("", text, root.copyAnyNumber) || "NONE";
        }

        function suppress(state: string): string {
            const on = state !== "off" && state !== "false" && state !== "0";
            PluginService.savePluginData(root.pluginId, "suppressBuiltin", on);
            return on ? "SUPPRESSED" : "RESTORED";
        }

        function status(): string {
            const list = root.visibleList();
            const timing = root.ownsTiming ? (root.lifetime > 0 ? root.lifetime + "s" : "urgency") : "shell";
            return [root.position, "lines=" + list.length + "/" + root.maxLines, "cap=" + NotificationService.maxVisibleNotifications + "/" + root.serviceCap, "tracked=" + root.tracked.length, "timing=" + timing, "suppressed=" + root.suppressionApplied, "copyCodes=" + root.copyCodes, "lastCode=" + (root.lastCode || "-")].join("\t");
        }
    }
}
