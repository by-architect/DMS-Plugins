import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import "translate.js" as Translate

// Everything in the window: what you type on top, its translation below, and
// every key. An Item of its own, apart from the layer-shell window around it,
// so the tests can drive it under qmltestrunner.
Rectangle {
    id: card

    // A TranslateEngine.
    property var engine: null
    signal closeRequested
    signal copyRequested(string text)

    readonly property bool keyboardReady: field.activeFocus
    readonly property var result: engine ? engine.result : null
    readonly property bool busy: !!engine && engine.busy
    readonly property string error: engine ? engine.error : ""

    // Enter came before the translation did: copy it once it is here.
    property bool copyWhenReady: false
    property string noteText: ""

    Binding {
        target: card.engine
        property: "text"
        value: field.text
        when: card.engine !== null
    }

    // The last text is still there, selected: typing replaces it.
    function opened() {
        copyWhenReady = false;
        noteText = "";
        field.forceActiveFocus();
        field.selectAll();
    }

    function copyResult() {
        if (busy || !result)
            return false;
        copyRequested(result.text);
        return true;
    }

    // Enter: the translation on the clipboard, and out of the way.
    function accept() {
        if (busy)
            copyWhenReady = true;
        else if (copyResult())
            closeRequested();
    }

    onBusyChanged: {
        if (busy || !copyWhenReady)
            return;
        copyWhenReady = false;
        accept();
    }

    function newLine() {
        field.remove(field.selectionStart, field.selectionEnd);
        field.insert(field.cursorPosition, "\n");
    }

    function copyKey(event) {
        return event.key === Qt.Key_C && event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier);
    }

    function handleKey(event) {
        const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
        if (!enter)
            copyWhenReady = false;
        if (event.key === Qt.Key_Escape) {
            closeRequested();
        } else if (enter && (event.modifiers & Qt.ShiftModifier)) {
            newLine();
        } else if (enter) {
            accept();
        } else if (copyKey(event)) {
            if (copyResult()) {
                noteText = "Copied";
                noteTimer.restart();
            }
        } else {
            return;
        }
        event.accepted = true;
    }

    Timer {
        id: noteTimer

        interval: 2000
        onTriggered: card.noteText = ""
    }

    // Ctrl+W and Ctrl+U in the field, as in every text field.
    EditKeys {
        id: editKeys
    }

    radius: Theme.cornerRadius * 1.5
    color: Theme.surfaceContainer
    border.color: Theme.outline
    border.width: 1

    // A click on the card is not a click outside it, and gives the keyboard
    // back to the field.
    MouseArea {
        anchors.fill: parent
        onClicked: field.forceActiveFocus()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.spacingL
        spacing: Theme.spacingM

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacingM

            DankIcon {
                name: "translate"
                size: 24
                color: Theme.primary
            }

            StyledText {
                objectName: "direction"
                Layout.fillWidth: true
                text: {
                    if (card.result)
                        return (card.result.source ? Translate.languageName(card.result.source) : "Detected") + "  →  " + Translate.languageName(card.result.target);
                    const first = Translate.languageName(card.engine ? card.engine.first : "");
                    return "Any language  →  " + first;
                }
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.Medium
                color: Theme.surfaceText
                elide: Text.ElideRight
            }

            DankSpinner {
                size: 18
                running: card.busy
                visible: card.busy
            }

            StyledText {
                text: card.noteText || (card.result ? Translate.SERVICE_NAMES[card.result.via] : "")
                font.pixelSize: Theme.fontSizeSmall
                color: card.noteText ? Theme.primary : Theme.surfaceVariantText
            }

            DankActionButton {
                iconName: "close"
                iconSize: 20
                onClicked: card.closeRequested()
            }
        }

        // ------------------------------------------------- what is typed
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 1
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHigh
            border.color: field.activeFocus ? Theme.primary : Theme.outlineMedium
            border.width: field.activeFocus ? 2 : 1

            Flickable {
                id: fieldFlick

                // Keeps the cursor in sight once the text is taller.
                function follow(r) {
                    if (contentY >= r.y)
                        contentY = r.y;
                    else if (contentY + height <= r.y + r.height)
                        contentY = r.y + r.height - height;
                }

                anchors.fill: parent
                anchors.margins: Theme.spacingM
                contentWidth: width
                contentHeight: field.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height

                TextEdit {
                    id: field

                    objectName: "field"
                    width: fieldFlick.width
                    height: Math.max(contentHeight, fieldFlick.height)
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    font.pixelSize: Theme.fontSizeLarge
                    font.family: Theme.fontFamily
                    color: Theme.surfaceText
                    selectionColor: Theme.withAlpha(Theme.primary, 0.35)
                    selectedTextColor: Theme.surfaceText
                    selectByMouse: true
                    focus: true
                    onCursorRectangleChanged: fieldFlick.follow(cursorRectangle)
                    Keys.forwardTo: [editKeys]
                    Keys.onShortcutOverride: event => {
                        if (editKeys.claims(event) || card.copyKey(event))
                            event.accepted = true;
                    }
                    Keys.onPressed: event => card.handleKey(event)
                }
            }

            StyledText {
                anchors.left: fieldFlick.left
                anchors.top: fieldFlick.top
                visible: field.text === "" && !field.preeditText
                text: "Type to translate"
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.surfaceVariantText
            }
        }

        // ----------------------------------------------- the translation
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 1
            radius: Theme.cornerRadius
            color: Theme.withAlpha(Theme.primary, 0.08)

            Flickable {
                id: resultFlick

                anchors.left: parent.left
                anchors.right: copyButton.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: Theme.spacingM
                contentWidth: width
                contentHeight: output.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height

                StyledText {
                    id: output

                    objectName: "output"
                    width: resultFlick.width
                    text: card.error || (card.result ? card.result.text : "")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.pixelSize: card.error ? Theme.fontSizeMedium : Theme.fontSizeLarge
                    color: card.error ? Theme.error : Theme.surfaceText
                    // The old one, until the new one is here.
                    opacity: card.busy ? 0.5 : 1
                }
            }

            DankActionButton {
                id: copyButton

                objectName: "copy"
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.spacingXS
                visible: card.result !== null
                iconName: "content_copy"
                iconSize: 18
                onClicked: {
                    if (card.copyResult()) {
                        card.noteText = "Copied";
                        noteTimer.restart();
                    }
                    field.forceActiveFocus();
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: "Enter copy and close · Shift+Enter new line · Ctrl+Shift+C copy · Ctrl+U clear · Esc close"
            font.pixelSize: Theme.fontSizeSmall - 1
            color: Theme.surfaceVariantText
            opacity: 0.8
            elide: Text.ElideRight
        }
    }
}
