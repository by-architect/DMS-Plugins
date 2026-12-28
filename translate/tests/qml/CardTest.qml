import QtQuick
import QtTest

// TranslateCard driven by real key presses, with a stand-in for the engine
// that answers when told to. Run by `node tests/translate.test.js`.
Item {
    id: root

    property int closes: 0
    property var copies: []

    width: 680
    height: 420

    QtObject {
        id: eng

        property string text: ""
        property string first: "tr"
        property string second: "en"
        property var result: null
        property string error: ""
        property bool busy: false

        onTextChanged: busy = text.trim() !== ""

        function answer(text) {
            result = {
                text: text,
                source: "en",
                target: "tr",
                via: "google"
            };
            busy = false;
        }
    }

    TranslateCard {
        id: card

        anchors.fill: parent
        engine: eng
        onCloseRequested: root.closes++
        onCopyRequested: text => root.copies = root.copies.concat([text])
    }

    TestCase {
        id: tc

        property var field: null

        name: "TranslateCard"
        when: windowShown

        function init() {
            field = findChild(card, "field");
            field.text = "";
            eng.result = null;
            eng.error = "";
            eng.busy = false;
            root.closes = 0;
            root.copies = [];
            card.opened();
            tryVerify(() => tc.field.activeFocus, 3000, "the field has the keyboard as it opens");
        }

        function test_typing_reaches_the_engine_and_shows_the_answer() {
            keyClick(Qt.Key_H);
            keyClick(Qt.Key_I);
            compare(eng.text, "hi");
            compare(findChild(card, "direction").text, "Any language  →  Turkish");
            eng.answer("selam");
            compare(findChild(card, "output").text, "selam");
            compare(findChild(card, "direction").text, "English  →  Turkish");
        }

        function test_opening_again_selects_the_old_text() {
            field.text = "old text";
            card.opened();
            keyClick(Qt.Key_A);
            compare(field.text, "a");
        }

        function test_enter_copies_and_closes() {
            keyClick(Qt.Key_A);
            eng.answer("bir");
            keyClick(Qt.Key_Return);
            compare(root.copies.join(), "bir");
            compare(root.closes, 1);
        }

        function test_enter_before_the_answer_waits_for_it() {
            keyClick(Qt.Key_A);
            keyClick(Qt.Key_Return);
            compare(root.closes, 0);
            eng.answer("bir");
            compare(root.copies.join(), "bir");
            compare(root.closes, 1);
        }

        function test_typing_on_after_enter_takes_it_back() {
            keyClick(Qt.Key_A);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_B);
            eng.answer("ab");
            compare(root.copies.length, 0);
            compare(root.closes, 0);
        }

        function test_enter_with_nothing_or_an_error_does_nothing() {
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_A);
            keyClick(Qt.Key_Return);
            eng.error = "No answer";
            eng.busy = false;
            compare(root.copies.length, 0);
            compare(root.closes, 0);
            compare(findChild(card, "output").text, "No answer");
        }

        function test_shift_enter_ctrl_shift_c_ctrl_u_and_esc() {
            keyClick(Qt.Key_A);
            keyClick(Qt.Key_Return, Qt.ShiftModifier);
            keyClick(Qt.Key_B);
            compare(field.text, "a\nb");
            eng.answer("x");
            keyClick(Qt.Key_C, Qt.ControlModifier | Qt.ShiftModifier);
            compare(root.copies.join(), "x");
            compare(root.closes, 0);
            keyClick(Qt.Key_U, Qt.ControlModifier);
            compare(field.text, "");
            keyClick(Qt.Key_Escape);
            compare(root.closes, 1);
        }
    }
}
