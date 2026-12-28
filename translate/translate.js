.pragma library

// Which way to translate, and what the two services are asked and answer.
// Nothing here touches the network: createTranslator() is given a function
// that does, so tests/translate.test.js can stand in for it.
//
// There are two languages, `first` and `second`. Text in `first` becomes
// `second`; text in anything else becomes `first`. The language is known only
// once a service has answered, so the first question guesses from the last
// answer, and a wrong guess costs one more.

// Codes as Google writes them; MyMemory takes the same ones.
var LANGUAGES = [["ar", "Arabic"], ["az", "Azerbaijani"], ["bg", "Bulgarian"], ["bs", "Bosnian"], ["ca", "Catalan"], ["cs", "Czech"], ["da", "Danish"], ["de", "German"], ["el", "Greek"], ["en", "English"], ["es", "Spanish"], ["et", "Estonian"], ["fa", "Persian"], ["fi", "Finnish"], ["fr", "French"], ["he", "Hebrew"], ["hi", "Hindi"], ["hr", "Croatian"], ["hu", "Hungarian"], ["hy", "Armenian"], ["id", "Indonesian"], ["it", "Italian"], ["ja", "Japanese"], ["ka", "Georgian"], ["kk", "Kazakh"], ["ko", "Korean"], ["ku", "Kurdish"], ["lt", "Lithuanian"], ["lv", "Latvian"], ["mk", "Macedonian"], ["nl", "Dutch"], ["no", "Norwegian"], ["pl", "Polish"], ["pt", "Portuguese"], ["ro", "Romanian"], ["ru", "Russian"], ["sk", "Slovak"], ["sl", "Slovenian"], ["sq", "Albanian"], ["sr", "Serbian"], ["sv", "Swedish"], ["th", "Thai"], ["tr", "Turkish"], ["uk", "Ukrainian"], ["ur", "Urdu"], ["uz", "Uzbek"], ["vi", "Vietnamese"], ["zh-CN", "Chinese (Simplified)"], ["zh-TW", "Chinese (Traditional)"]];

var SERVICE_NAMES = {
    google: "Google",
    mymemory: "MyMemory"
};

var MAX_CHARS = 5000;
// MyMemory's own limit for one question, in bytes.
var MYMEMORY_MAX_BYTES = 500;
// How long to leave Google alone once it has refused us.
var GOOGLE_PAUSE_MS = 10 * 60 * 1000;

// "en-GB" and "en" are one language, and so are the old and new codes.
function base(code) {
    const c = String(code || "").toLowerCase().split(/[-_]/)[0];
    return {
        iw: "he",
        nb: "no",
        nn: "no"
    }[c] || c;
}

function sameLanguage(a, b) {
    return base(a) !== "" && base(a) === base(b);
}

function languageName(code) {
    const exact = LANGUAGES.find(l => l[0] === code) || LANGUAGES.find(l => base(l[0]) === base(code));
    return exact ? exact[1] : String(code || "");
}

function byteLength(text) {
    return encodeURIComponent(text).replace(/%[0-9A-F]{2}/g, "x").length;
}

// ------------------------------------------------------------ the services
// ask: { method, url, body }. read: (status, text) -> { text, source } or
// { same: true } when the text already is in the target language, or
// { error, refused }.

function _refusal(name, status) {
    if (status === 0)
        return {
            error: "No answer from " + name + ". Check the connection."
        };
    if (status === 429 || status === 403)
        return {
            error: name + " is refusing requests for now. Try again later.",
            refused: true
        };
    return {
        error: name + " could not translate this (error " + status + ")."
    };
}

function googleAsk(text, target) {
    const url = "https://translate.googleapis.com/translate_a/single?client=gtx&ie=UTF-8&oe=UTF-8&dt=t&sl=auto&tl=" + encodeURIComponent(target);
    const q = "q=" + encodeURIComponent(text);
    // An address has a length limit; a body does not.
    return q.length < 1800 ? {
        method: "GET",
        url: url + "&" + q,
        body: ""
    } : {
        method: "POST",
        url: url,
        body: q
    };
}

// [[["Merhaba", "Hello", ...], ...one per sentence], null, "en", ...]
function googleRead(status, text) {
    if (status !== 200)
        return _refusal("Google", status);
    try {
        const r = JSON.parse(text);
        const out = r[0].map(s => s && typeof s[0] === "string" ? s[0] : "").join("");
        if (out !== "")
            return {
                text: out,
                source: String(r[2] || "")
            };
    } catch (e) {}
    return {
        error: "Google sent an answer that could not be read."
    };
}

function myMemoryAsk(text, target) {
    return {
        method: "GET",
        url: "https://api.mymemory.translated.net/get?langpair=" + encodeURIComponent("autodetect|" + target) + "&q=" + encodeURIComponent(text),
        body: ""
    };
}

function _unescape(s) {
    return s.replace(/&#(\d+);/g, (m, n) => String.fromCharCode(Number(n))).replace(/&quot;/g, "\"").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
}

// Its real status is in the body, sometimes as a string, under an HTTP 200.
function myMemoryRead(status, text) {
    let r = null;
    try {
        r = JSON.parse(text);
    } catch (e) {}
    if (!r || !r.responseData)
        return status === 200 ? {
            error: "MyMemory sent an answer that could not be read."
        } : _refusal("MyMemory", status);
    const said = String(r.responseData.translatedText || "");
    const code = Number(r.responseStatus) || status;
    if (/TWO DISTINCT LANGUAGES/i.test(said))
        return {
            same: true
        };
    if (r.quotaFinished === true || code === 429 || /^MYMEMORY WARNING/i.test(said))
        return {
            error: "MyMemory's free limit for today is used up.",
            refused: true
        };
    if (code !== 200 || said === "")
        return _refusal("MyMemory", code === 200 ? 502 : code);
    return {
        text: _unescape(said),
        source: String(r.responseData.detectedLanguage || "")
    };
}

var SERVICES = {
    google: {
        ask: googleAsk,
        read: googleRead
    },
    mymemory: {
        ask: myMemoryAsk,
        read: myMemoryRead
    }
};

// ----------------------------------------------------------- the translator

// env.request({ method, url, body }, done(status, text)), env.now().
//
// translate(text, { first, second, service }, done): service is "google",
// "mymemory" or "auto" (Google, and MyMemory when Google does not answer).
// done gets { text, source, target, via } or { error }, once -- or never, when
// a newer text or cancel() came first.
function createTranslator(env) {
    let serial = 0;
    let lastSource = "";
    let googlePausedUntil = 0;
    let cache = [];

    function services(choice, text) {
        if (choice === "google" || choice === "mymemory")
            return [choice];
        const fits = byteLength(text) <= MYMEMORY_MAX_BYTES;
        if (!fits)
            return ["google"];
        return env.now() < googlePausedUntil ? ["mymemory"] : ["google", "mymemory"];
    }

    // One service, asked once, or twice when the first guess was wrong.
    function run(name, text, o, mine, done) {
        const service = SERVICES[name];
        const other = t => t === o.first ? o.second : o.first;
        const ask = (target, second) => env.request(service.ask(text, target), (status, body) => {
                if (mine !== serial)
                    return;
                const a = service.read(status, body);
                if (a.error) {
                    done(a);
                    return;
                }
                const source = a.same ? target : a.source;
                const wanted = source === "" ? target : sameLanguage(source, o.first) ? o.second : o.first;
                if (!second && wanted !== target) {
                    ask(other(target), true);
                    return;
                }
                if (a.same) {
                    done({
                        error: "Could not tell which language this is."
                    });
                    return;
                }
                if (source !== "")
                    lastSource = source;
                done({
                    text: a.text,
                    source: source,
                    target: target,
                    via: name
                });
            });
        ask(sameLanguage(lastSource, o.first) ? o.second : o.first, false);
    }

    function translate(text, o, done) {
        const mine = ++serial;
        if (sameLanguage(o.first, o.second)) {
            done({
                error: "Pick two different languages in the settings."
            });
            return;
        }
        if (text.length > MAX_CHARS) {
            done({
                error: "Too long: at most " + MAX_CHARS + " characters at a time."
            });
            return;
        }
        if (o.service === "mymemory" && byteLength(text) > MYMEMORY_MAX_BYTES) {
            done({
                error: "Too long for MyMemory, which takes about " + MYMEMORY_MAX_BYTES + " characters."
            });
            return;
        }
        const key = [o.first, o.second, o.service, text].join("\n");
        const hit = cache.find(c => c.key === key);
        if (hit) {
            done(hit.result);
            return;
        }
        const list = services(o.service, text);
        const next = i => run(list[i], text, o, mine, r => {
                if (r.refused && list[i] === "google")
                    googlePausedUntil = env.now() + GOOGLE_PAUSE_MS;
                if (r.error && i + 1 < list.length) {
                    next(i + 1);
                    return;
                }
                if (!r.error)
                    cache = [
                        {
                            key: key,
                            result: r
                        }
                    ].concat(cache).slice(0, 50);
                done(r);
            });
        next(0);
    }

    return {
        translate: translate,
        cancel: () => {
            serial++;
        }
    };
}
