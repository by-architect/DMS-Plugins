"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const os = require("node:os");
const path = require("node:path");
const vm = require("node:vm");
const exec = require("node:util").promisify(require("node:child_process").execFile);
const plugin = path.resolve(__dirname, "..");
const usage = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(plugin, "usage.js"), "utf8"), usage);

const now = Date.parse("2026-12-18T20:00:00Z");
const claude = {
    auth_index: "a", provider: "claude", success: 12, failed: 1,
    recent_requests: [{time: "19:00", success: 4, failed: 1}],
    quota: {observed_at: new Date(now).toISOString(), signals: {
        "Anthropic-Ratelimit-Unified-5h-Utilization": "0.56",
        "Anthropic-Ratelimit-Unified-5h-Reset": String(now / 1000 + 9000),
        "anthropic-ratelimit-unified-7d-utilization": "0",
        "anthropic-ratelimit-unified-7d-reset": String(now / 1000 + 86400)
    }}
};
const codex = {
    auth_index: "b", provider: "codex",
    quota: {observed_at: new Date(now).toISOString(), signals: {
        "X-Codex-Primary-Used-Percent": "67",
        "X-Codex-Primary-Window-Minutes": "300",
        "X-Codex-Primary-Reset-After-Seconds": "1800",
        "X-Codex-Secondary-Used-Percent": "81",
        "X-Codex-Secondary-Window-Minutes": "10080",
        "X-Codex-Secondary-Reset-At": String(now / 1000 + 86400)
    }}
};
const weeklyCodex = {
    auth_index: "c", provider: "codex",
    quota: {observed_at: new Date(now).toISOString(), signals: {
        "X-Codex-Primary-Used-Percent": "2",
        "X-Codex-Primary-Window-Minutes": "10080",
        "X-Codex-Primary-Reset-After-Seconds": "600000",
        "X-Codex-Primary-Reset-At": String(now / 1000 + 600000),
        "X-Codex-Secondary-Used-Percent": "0",
        "X-Codex-Secondary-Window-Minutes": "0",
        "X-Codex-Secondary-Reset-After-Seconds": "0"
    }}
};
const a = usage.account(claude);
const b = usage.account(codex);
assert.equal(usage.pace(a.windows[0], now).label, "6 points over pace");
assert.equal(a.windows[1].used, 0);
assert.equal(usage.duration(1581), "1d 2h 21m");
assert.equal(b.windows[0].reset, now + 1800000);
assert.equal(b.windows[1].used, 81);
assert.equal(usage.current([a, b], "", now), b);
assert.equal(usage.current([a, b], "a", now), a);
assert.equal(usage.current([a, b], "", now + 1800000), a);
assert.equal(usage.current([], "", now), null);
assert.equal(usage.pace(b.windows[0], now + 1800000), null);

// An empty Codex slot must neither invent a five-hour limit nor replace the week.
const emptySlot = usage.account({provider: "codex", quota: {signals: {
    "X-Codex-Primary-Window-Minutes": "0",
    "X-Codex-Primary-Used-Percent": "0",
    "X-Codex-Secondary-Window-Minutes": "10080",
    "X-Codex-Secondary-Used-Percent": "42"
}}});
assert.equal(emptySlot.windows.length, 1);
assert.equal(usage.primary(emptySlot, now).used, 42);
assert.equal(usage.windows("codex", weeklyCodex.quota)[0].used, 2);

// The management panel reports what remains. The header and pace use
// consumption. The same week must give both readings and the same reset.
const checked = Date.parse("2026-12-29T17:36:00+03:00");
const resets = Date.parse("2027-01-05T12:45:00+03:00");
const window = usage.windows("codex", {observed_at: new Date(checked).toISOString(), signals: {
    ...weeklyCodex.quota.signals,
    "X-Codex-Primary-Used-Percent": "38",
    "X-Codex-Primary-Reset-At": String(resets / 1000)
}})[0];
assert.equal(usage.amount(window, true), "62% left");
assert.equal(usage.amount(window, false), "38% used");
assert.equal(usage.duration((window.reset - checked) / 60000), "6d 19h 9m");
assert.equal(usage.pace(window, checked).label, "35 points over pace");
assert.equal(usage.amount(a.windows[0], true), "44% left");
for (const used of [0, 37.5, 99.9, 100, 101]) {
    assert.equal(usage.percent({used}, true) + usage.percent({used}, false), 100);
    assert.ok(usage.percent({used}, true) >= 0);
}

// Zero usage is valid. Switch only when the five-hour limit is absent or expires.
const unused = usage.account({provider: "claude", quota: {signals: {
    "anthropic-ratelimit-unified-5h-utilization": "0",
    "anthropic-ratelimit-unified-7d-utilization": "0.27"
}}});
assert.equal(usage.primary(unused, now).minutes, 300);
const weekly = usage.account(weeklyCodex);
assert.equal(usage.primary(weekly, now).minutes, 10080);
assert.equal(usage.primary(weekly, now).reset, now + 600000000);
assert.equal(usage.primary(usage.current([a, weekly], "c", now), now).used, 2);
assert.equal(usage.primary(a, now).minutes, 300);
assert.equal(usage.primary(a, a.windows[0].reset).used, 0);
assert.equal(usage.primary(b, b.windows[0].reset).used, 81);
assert.equal(usage.primary(b, b.windows[1].reset), null);
assert.equal(usage.primary(null, now), null);
assert.equal(usage.current([weekly, unused], "", now), unused);
assert.equal(usage.current([a, weekly], "", a.windows[0].reset), weekly);

assert.equal(usage.windows("claude", {signals: {
    "anthropic-ratelimit-unified-5h-utilization": "bad",
    "anthropic-ratelimit-unified-7d-utilization": null
}}).length, 0);
assert.equal(usage.account({provider: "codex", model_quotas: {gpt: codex.quota}}).windows[0].used, 67);
console.log("Quota windows, pace, account selection and expiry passed");

async function testReader() {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "cli-proxy-test-"));
    const file = path.join(tmp, "sample");
    const server = http.createServer();
    let status = 200;
    let body = {files: [
        {...claude, email: "omit-me", id_token: "omit-me", model_quotas: {sonnet: claude.quota}},
        {...codex, path: "omit-me"}, {...codex, disabled: true},
        {...weeklyCodex, model_quotas: {gpt: weeklyCodex.quota}}
    ]};
    let calls = 0;
    server.on("request", (req, res) => {
        calls++;
        assert.equal(req.url, "/v8/management/credentials");
        assert.equal(req.method, "GET");
        assert.equal(req.headers.authorization, "Bearer sample-value");
        res.writeHead(status);
        res.end(JSON.stringify(body));
    });
    try {
        await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
        const base = "http://127.0.0.1:" + server.address().port + "/v1/";
        async function read() {
            const result = await exec("bash", [path.join(plugin, "read-usage.sh"), base, "~/sample"],
                {env: {...process.env, HOME: tmp}}).catch(e => e);
            assert.doesNotMatch(result.stdout + result.stderr, /omit-me|sample-value/);
            return JSON.parse(result.stdout);
        }
        assert.match((await read()).error, /key file/);
        fs.writeFileSync(file, "sample-value\nsecond line");
        assert.match((await read()).error, /one password/);
        assert.equal(calls, 0);
        fs.writeFileSync(file, "sample-value\r\n");
        const data = await read();
        for (const observation of [data.accounts[2].quota, data.accounts[2].model_quotas.gpt])
            assert.doesNotMatch(JSON.stringify(observation.signals), /x-codex-secondary-/i);
        const accounts = data.accounts.map(usage.account);
        assert.equal(accounts.length, 3);
        assert.equal(accounts[0].recent[0].success, 4);
        assert.equal(accounts[0].models[0].name, "sonnet");
        assert.equal(usage.primary(accounts[0], now).minutes, 300);
        assert.equal(usage.primary(accounts[0], now + 9000000).used, 0);
        assert.equal(usage.primary(accounts[1], now).used, 67);
        assert.equal(usage.primary(accounts[1], now + 1800000).used, 81);
        assert.equal(usage.primary(accounts[2], now).used, 2);
        assert.equal(usage.primary(accounts[2], now).minutes, 10080);
        assert.equal(usage.primary(accounts[2], now).reset, now + 600000000);
        body = {error: "omit-me"};
        assert.match((await read()).error, /Unexpected response/);
        status = 401;
        const rejected = await read();
        assert.match(rejected.error, /Access denied/);
        assert.equal(rejected.denied, true);
        assert.equal(calls, 3);
        await new Promise(resolve => server.close(resolve));
        assert.match((await read()).error, /Cannot reach/);
        console.log("Local management server, filtering and error handling passed");
    } finally {
        if (server.listening)
            server.close();
        fs.rmSync(tmp, {recursive: true, force: true});
    }
}

testReader().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
