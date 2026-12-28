import QtQuick
import QtTest

// TranslateEngine against the real services, for `--live`.
Item {
    TranslateEngine {
        id: engine
    }

    TestCase {
        name: "TranslateLive"

        function say(text) {
            engine.text = text;
            verify(engine.busy);
            tryVerify(() => !engine.busy, 25000);
            compare(engine.error, "");
            console.log(engine.result.via + ": " + engine.result.source + " > " + engine.result.target + ": " + engine.result.text);
            return engine.result;
        }

        function test_both_ways_data() {
            return [
                { tag: "auto" },
                { tag: "mymemory" }
            ];
        }

        function test_both_ways(row) {
            engine.service = row.tag;
            compare(say("Good morning, how are you today?").target, "tr");
            compare(say("Bugün hava çok güzel, dışarı çıkalım mı?").target, "en");
            compare(say("Guten Morgen, wie geht es dir?").target, "tr");
            verify(say("The first line is here.\nThe second line is \"quoted\" & done.").text.length > 10);
        }
    }
}
