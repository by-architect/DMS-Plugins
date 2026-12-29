"use strict";

const assert = require("node:assert/strict");
const {execFileSync} = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const ps = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, "../processes.js"), "utf8").replace(".pragma library", ""), ps);

const table = ps.parse([
    "  20 me 90.3 0.1 500 /bin/compiler  app",
    "  22 me 60.0 0.1 850 /nix/store/tools/browser --profile First  Tab",
    "  23 me 10.1 0.1 920 /bin/browser --profile Other",
    "  21 me  0.2 9.5 1572864 /bin/worker --project app",
    "   2 root 0.0 0.0 0 [kworker/0:1]",
    "  24 me  0.1 0.0 5 /bin/ps -eo pid=,args=",
    "bad data"
].join("\n"), "/bin/ps");
const ids = (query, byMemory, limit) => Array.from(ps.results(table, query, byMemory, limit), p => p.pid);
assert.deepEqual(ids("", true, 3), ["21", "23", "22"]);
assert.deepEqual(ids(" BROWSER ", true, 1), ["23"]);
assert.deepEqual(ids("profile first", true, 1), ["22"]);
assert.deepEqual(ids("unmatched", true, 15), []);
assert.deepEqual(ids("", false, 15), ["20", "22", "23", "21", "2"], "kill keeps its CPU ordering");
assert.equal(table[1].args, "/nix/store/tools/browser --profile First  Tab");
assert.equal(table[1].display, "browser");
assert.equal(table[4].display, "[kworker/0:1]");
assert.equal(ps.memorySize(500), "500 KiB");
assert.equal(ps.memorySize(1536), "1.5 MiB");
assert.equal(ps.memorySize(1572864), "1.50 GiB");
console.log("Memory order, CPU order, filtering, command lines and sizes passed");

const [bin, ...args] = ps.command("ps");
const snapshot = ps.parse(execFileSync(bin, args, {encoding: "utf8", maxBuffer: 32 * 1024 * 1024}), bin);
assert.ok(snapshot.some(p => p.pid === String(process.pid) && p.rss > 0));
const top = ps.results(snapshot, "", true, 5);
assert.equal(top[0].rss, Math.max(...snapshot.map(p => p.rss)));
console.log("Live process list passed");
