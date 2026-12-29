// The MatrixProject host uses port 8017 on the private network.
var defaultServer = "http://100.70.50.1:8017";
var defaultKeyFile = "~/Projects/DMSPlugins/secrets/cliproxyapi-management.txt";
var fiveHourMinutes = 300;
var weeklyMinutes = 10080;

function number(value) {
    if (typeof value !== "number" && (typeof value !== "string" || !value.trim()))
        return null;
    const n = Number(value);
    return isFinite(n) && n >= 0 ? n : null;
}

function windows(provider, quota) {
    const headers = {};
    for (const key of Object.keys(quota.signals || {}))
        headers[key.toLowerCase()] = quota.signals[key];

    const observed = Date.parse(quota.observed_at) || 0;
    const result = {};
    function add(minutes, used, reset) {
        if (used === null || !minutes)
            return;
        result[minutes] = { minutes, used, reset: reset || 0, observed };
    }

    if (provider === "claude") {
        for (const period of ["5h", "7d"]) {
            const prefix = "anthropic-ratelimit-unified-" + period + "-";
            const fraction = number(headers[prefix + "utilization"]);
            add(period === "5h" ? fiveHourMinutes : weeklyMinutes, fraction === null ? null : fraction * 100,
                number(headers[prefix + "reset"]) * 1000);
        }
    } else if (provider === "codex") {
        // A weekly-only plan can return the week in the primary slot.
        for (const slot of ["primary", "secondary"]) {
            const prefix = "x-codex-" + slot + "-";
            // Only infer a missing duration. A zero-length slot is inactive.
            const duration = headers[prefix + "window-minutes"];
            const minutes = duration === undefined
                ? (slot === "primary" ? fiveHourMinutes : weeklyMinutes) : number(duration);
            const after = number(headers[prefix + "reset-after-seconds"]);
            const reset = number(headers[prefix + "reset-at"]) * 1000 ||
                (observed && after !== null ? observed + after * 1000 : 0);
            add(minutes, number(headers[prefix + "used-percent"]), reset);
        }
    }
    return Object.values(result);
}

function priority(w) {
    return w.minutes === fiveHourMinutes ? 0 : w.minutes === weeklyMinutes ? 1 : 2;
}

function account(file, index) {
    const provider = String(file.provider || "unknown").toLowerCase();
    const label = provider === "claude" ? "Claude" : provider === "codex" ? "Codex" : provider;
    const models = Object.keys(file.model_quotas || {}).map(name => ({
        name, windows: windows(provider, file.model_quotas[name])
    }));
    // Some responses only carry observations under a model. Use the newest
    // reading for each window without adding up shared subscription limits.
    const latest = {};
    for (const row of [windows(provider, file.quota || {})].concat(models.map(m => m.windows))) {
        for (const w of row) {
            if (!latest[w.minutes] || latest[w.minutes].observed < w.observed)
                latest[w.minutes] = w;
        }
    }
    const recent = (file.recent_requests || []).map(r => ({
        time: String(r.time || ""), success: number(r.success) || 0, failed: number(r.failed) || 0
    }));
    return {
        id: file.auth_index || provider + index, label, models, recent,
        unavailable: !!file.unavailable,
        success: number(file.success), failed: number(file.failed),
        windows: Object.values(latest).sort((a, b) => priority(a) - priority(b) || a.minutes - b.minutes)
    };
}

function live(w, now) {
    return !w.reset || w.reset > now;
}

function primary(account, now) {
    return account?.windows.find(w => live(w, now)) ?? null;
}

function current(accounts, selectedId, now) {
    const chosen = accounts.find(a => a.id === selectedId);
    if (chosen)
        return chosen;
    // Auto follows the busiest five-hour window, then the busiest week.
    let best = accounts[0] || null;
    let top = null;
    for (const a of accounts) {
        const w = primary(a, now);
        if (w && (!top || priority(w) < priority(top) ||
                (priority(w) === priority(top) && w.used > top.used))) {
            best = a;
            top = w;
        }
    }
    return best;
}

function duration(minutes) {
    const parts = [];
    if (minutes >= 1440)
        parts.push(Math.floor(minutes / 1440) + "d");
    if (minutes % 1440 >= 60)
        parts.push(Math.floor(minutes % 1440 / 60) + "h");
    if (minutes % 60 || !parts.length)
        parts.push(minutes % 60 + "m");
    return parts.join(" ");
}

// The management panel rounds the remaining share. Keep both labels
// complementary even when a provider reports a fraction of a percent.
function percent(w, remaining) {
    const left = Math.round(100 - Math.min(100, w.used));
    return remaining ? left : 100 - left;
}

function amount(w, remaining) {
    return percent(w, remaining) + (remaining ? "% left" : "% used");
}

function pace(w, now) {
    if (!w || !w.reset || !live(w, now))
        return null;
    const elapsed = Math.max(0, 1 - (w.reset - now) / (w.minutes * 60000));
    const delta = Math.round(w.used - elapsed * 100);
    return { elapsed, over: delta >= 5,
        label: Math.abs(delta) < 5 ? "On pace" : Math.abs(delta) + " points " + (delta > 0 ? "over" : "under") + " pace" };
}
