import QtQuick
import "translate.js" as Translate

// `text` in, `result` out: waits for a pause in the typing, asks, and drops
// answers to a text that has changed since. Plain QtQuick only, so the tests
// run it under qmltestrunner.
Item {
    id: root

    property string text: ""
    property string first: "tr"
    property string second: "en"
    // "auto", "google" or "mymemory"
    property string service: "auto"
    property int timeoutMs: 10000

    // { text, source, target, via }, or null. The last one stays while a new
    // one is on its way, so the window does not flicker with every key.
    property var result: null
    property string error: ""
    // From the first key until the answer to the last one.
    property bool busy: false

    readonly property string _wanted: [text.trim(), first, second, service].join("\n")
    property var _translator: null
    property var _requests: []

    on_WantedChanged: _restart()
    Component.onCompleted: {
        _translator = Translate.createTranslator({
            request: root._request,
            now: () => Date.now()
        });
        _restart();
    }
    Component.onDestruction: _abort()

    function _restart() {
        if (!_translator)
            return;
        _translator.cancel();
        _abort();
        error = "";
        if (text.trim() === "") {
            pause.stop();
            busy = false;
            result = null;
            return;
        }
        busy = true;
        pause.restart();
    }

    function _go() {
        _translator.translate(text.trim(), {
            first: first,
            second: second,
            service: service
        }, r => {
            root.error = r.error || "";
            root.result = r.error ? null : r;
            // Last: the window acts on what is there once this turns false.
            root.busy = false;
        });
    }

    function _abort() {
        const open = _requests;
        _requests = [];
        for (const xhr of open)
            xhr.abort();
    }

    // Qt's XMLHttpRequest has no timeout of its own, hence the timer.
    function _request(req, done) {
        const xhr = new XMLHttpRequest();
        const timer = timeoutComponent.createObject(root, {
            interval: root.timeoutMs
        });
        const finish = (status, body) => {
            const i = root._requests.indexOf(xhr);
            timer.stop();
            timer.destroy();
            // Not there: aborted, and nobody waits for it.
            if (i < 0)
                return;
            root._requests.splice(i, 1);
            done(status, body);
        };
        let finished = false;
        const once = (status, body) => {
            if (finished)
                return;
            finished = true;
            finish(status, body);
        };
        root._requests.push(xhr);
        timer.triggered.connect(() => {
            once(0, "");
            xhr.abort();
        });
        xhr.onreadystatechange = () => {
            if (xhr.readyState === XMLHttpRequest.DONE)
                once(xhr.status, xhr.responseText || "");
        };
        xhr.open(req.method, req.url);
        if (req.method === "POST")
            xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded;charset=UTF-8");
        timer.start();
        xhr.send(req.body);
    }

    Component {
        id: timeoutComponent

        Timer {}
    }

    Timer {
        id: pause

        // MyMemory counts characters per day, so it is asked less often.
        interval: root.service === "mymemory" ? 900 : 450
        onTriggered: root._go()
    }
}
