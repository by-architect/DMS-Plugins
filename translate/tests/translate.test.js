#!/usr/bin/env node
// Which way a text is translated, what the services' answers mean, and the
// window's keys pressed for real under qmltestrunner (skipped without a Qt 6
// in the Nix store).
//
//   node translate/tests/translate.test.js          no network
//   node translate/tests/translate.test.js --live   also asks the real services
"use strict";

const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");
const vm = require("vm");
const { spawnSync } = require("child_process");

const DIR = path.join(__dirname, "..");
const T = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(DIR, "translate.js"), "utf8").replace(/^\.pragma library/, ""), T);

let failed = 0;
function test(name, fn) {
    try {
        fn();
        console.log("ok   " + name);
    } catch (e) {
        failed++;
        console.log("FAIL " + name + "\n     " + String(e.message).split("\n").join("\n     "));
    }
}

const google = (text, source) => [200, JSON.stringify([[[text, "x", null], null], null, source])];
const memory = (text, source) => [200, JSON.stringify({ responseData: { translatedText: text, detectedLanguage: source }, quotaFinished: false, responseStatus: 200 })];
const sameLanguages = [200, JSON.stringify({ responseData: { translatedText: "PLEASE SELECT TWO DISTINCT LANGUAGES" }, responseStatus: "403" })];

// A translator whose questions are answered from a list, in order.
function make(answers) {
    const asked = [];
    const env = { t: 0, now: () => env.t, hold: null };
    env.request = (req, done) => {
        const u = new URL(req.url);
        asked.push((u.host.includes("google") ? "google " : "mymemory ") + (u.searchParams.get("tl") || u.searchParams.get("langpair").split("|")[1]));
        const a = answers.shift();
        if (env.hold)
            env.hold.push(() => done(a[0], a[1]));
        else
            done(a[0], a[1]);
    };
    const tr = T.createTranslator(env);
    const go = (text, o) => {
        let out = null;
        tr.translate(text, Object.assign({ first: "tr", second: "en", service: "auto" }, o), r => out = r);
        return out;
    };
    return { asked, env, tr, go };
}

test("anything becomes Turkish, and Turkish becomes English", () => {
    const m = make([google("Merhaba", "en"), google("selam", "tr"), google("hi", "tr"), google("hey", "tr"), google("hello", "de"), google("merhaba", "de")]);
    assert.strictEqual(m.go("Hello").text, "Merhaba");
    const back = m.go("selam");
    assert.strictEqual(back.text + back.source + back.target, "hitren");
    // the last text was Turkish: the next one is guessed to be
    assert.strictEqual(m.go("hey dostum").text, "hey");
    assert.strictEqual(m.go("Hallo").text, "merhaba");
    assert.deepStrictEqual(m.asked, ["google tr", "google tr", "google en", "google en", "google en", "google tr"]);
});

test("the two languages can be any two", () => {
    const m = make([google("Hallo", "tr"), google("Hallo", "de"), google("Bonjour", "de")]);
    assert.strictEqual(m.go("merhaba", { first: "de", second: "fr" }).target, "de");
    assert.strictEqual(m.go("Hallo", { first: "de", second: "fr" }).text, "Bonjour");
    assert.ok(/two different/.test(m.go("x", { first: "en", second: "en" }).error));
});

test("MyMemory answers when Google does not, and Google is left alone a while", () => {
    const m = make([[429, "<html>"], memory("Merhaba", "en"), sameLanguages, memory("Hello &amp; &quot;hi&quot;", "tr"), google("Hello", "tr")]);
    assert.strictEqual(m.go("Hello").via, "mymemory");
    const r = m.go("merhaba");
    assert.strictEqual(r.text + r.source + r.target, 'Hello & "hi"tren');
    m.env.t = 11 * 60 * 1000;
    assert.strictEqual(m.go("merhabalar").via, "google");
    assert.deepStrictEqual(m.asked, ["google tr", "mymemory tr", "mymemory tr", "mymemory en", "google en"]);
});

test("a service picked in the settings is the only one asked", () => {
    const m = make([[500, ""], [0, ""]]);
    assert.ok(/Google/.test(m.go("Hello", { service: "google" }).error));
    assert.ok(/No answer from MyMemory/.test(m.go("Hello", { service: "mymemory" }).error));
    assert.strictEqual(m.asked.length, 2);
});

test("only the newest text gets an answer, and one asked before is remembered", () => {
    const m = make([google("bir", "en"), google("iki", "en")]);
    m.env.hold = [];
    const got = [];
    const o = { first: "tr", second: "en", service: "auto" };
    m.tr.translate("one", o, r => got.push(r.text));
    m.tr.translate("two", o, r => got.push(r.text));
    m.env.hold.forEach(f => f());
    assert.deepStrictEqual(got, ["iki"]);
    assert.strictEqual(m.go("two").text, "iki");
    assert.strictEqual(m.asked.length, 2);
});

test("long texts, used-up limits and answers that make no sense", () => {
    const quota = [200, JSON.stringify({ responseData: { translatedText: "MYMEMORY WARNING: YOU USED ALL" }, responseStatus: 429 })];
    const m = make([quota, [200, "nonsense"]]);
    assert.ok(/used up/.test(m.go("a", { service: "mymemory" }).error));
    assert.ok(/Too long/.test(m.go("ş".repeat(300), { service: "mymemory" }).error));
    assert.ok(/Too long/.test(m.go("a".repeat(5001)).error));
    // too long for MyMemory: Google alone, in a body
    assert.ok(/could not be read/.test(m.go("a".repeat(3000)).error));
    assert.strictEqual(T.googleAsk("a".repeat(3000), "tr").method, "POST");
    assert.strictEqual(T.googleAsk("a & b\nc", "tr").url.split("&q=")[1], "a%20%26%20b%0Ac");
});

test("codes and names", () => {
    assert.ok(T.sameLanguage("en-GB", "en") && T.sameLanguage("iw", "he") && !T.sameLanguage("", ""));
    assert.strictEqual(T.languageName("zh-TW") + T.languageName("en-US") + T.languageName("xx"), "Chinese (Traditional)Englishxx");
});

function qt() {
    const r = spawnSync("sh", ["-c", 'QS="$(readlink -f "$(command -v quickshell)")"; for b in "$(dirname "$QS")/.quickshell-wrapped" "$QS"; do [ -f "$b" ] && ldd "$b" 2>/dev/null | sed -n "s|.*=> \\(/nix/store/[^/]*qtdeclarative[^/]*\\)/lib/libQt6Quick\\.so.*|\\1|p"; done; find /nix/store -maxdepth 1 -type d -name "*-qtdeclarative-6.*" 2>/dev/null | sort -V | tail -1'], { encoding: "utf8" });
    return (r.stdout || "").split("\n").find(d => d && fs.existsSync(d + "/bin/qmltestrunner")) || "";
}

// Runs one QML test from a scratch folder holding the plugin's files.
function qml(name) {
    const lib = qt();
    if (!lib) {
        console.log("     (skipped: no Qt 6 test runner found)");
        return;
    }
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "translate-qml-"));
    try {
        for (const f of fs.readdirSync(DIR).filter(f => /\.(js|qml)$/.test(f)))
            fs.copyFileSync(path.join(DIR, f), path.join(dir, f));
        fs.copyFileSync(path.join(__dirname, "qml", name), path.join(dir, "tst_" + name));
        const r = spawnSync(lib + "/bin/qmltestrunner", ["-import", lib + "/lib/qt-6/qml", "-import", path.join(__dirname, "qml", "stubs"), "-input", path.join(dir, "tst_" + name)], {
            encoding: "utf8",
            timeout: 150000,
            env: Object.assign({}, process.env, { QT_QPA_PLATFORM: "offscreen" })
        });
        const out = (r.stdout || "") + (r.stderr || "");
        out.split("\n").filter(l => /^QDEBUG/.test(l)).forEach(l => console.log("     " + l.replace(/^.*?\) /, "")));
        assert.ok(/^Totals: \d+ passed, 0 failed/m.test(out) && !/TypeError|ReferenceError/.test(out), out);
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
}

test("the window's keys, pressed for real", () => qml("CardTest.qml"));
if (process.argv.includes("--live"))
    test("live: both ways through the real services", () => qml("LiveTest.qml"));

console.log(failed ? failed + " FAILED" : "all passed");
process.exitCode = failed ? 1 : 0;
