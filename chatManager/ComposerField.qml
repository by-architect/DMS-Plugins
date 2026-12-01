import QtQuick
import qs.DCommon.Common
import qs.Widgets
import qs.DCommon.Widgets

// The composer's text field: one line until there is more to say.
//
// The composer used DTextField, which is a single-line TextInput: a newline
// could not be typed, and a block of code pasted in arrived as one long line --
// so the Markdown the window now renders, code blocks and lists above all,
// could not be written. DTextEdit is multi-line, but a fixed, notes-sized
// box with its editor out of reach, so Return could not be told apart from
// Shift+Return there. This is DTextField's look over a TextEdit that grows a
// line at a time, up to maxLines, and scrolls after that.
//
// Keys, which tests/tst_keys.qml pins down:
//   Return        submitted() -- the composer sends
//   Shift+Return  a new line, inserted as "\n" (TextEdit's own inserts U+2028,
//                 which no chat service treats as a line break)
//   Ctrl+Return   not ours: the conversation opens the selected message with it
//   Up            upOnEmpty() when there is nothing typed -- the composer edits
//                 the last message sent; with text, the cursor moves as ever
//   Tab           tabbed() -- the conversation goes back to where conversations
//                 are picked; a tab character is never what a chat message wants
//   Ctrl+W        delete the word before the cursor, and Ctrl+U everything
//                 (EditKeys.qml, as in every text field)
//
// While completing -- the "@" picker is open over the field -- Up, Down, Tab,
// Return and Escape are the picker's: completionKey(key), and nothing else.
StyledRect {
    id: root

    property alias text: edit.text
    property alias cursorPosition: edit.cursorPosition
    property string placeholderText: ""
    property var keyForwardTargets: []
    property int maxLines: 8

    // Whether a list of completions is open over the field, which then gets
    // the keys that choose from it.
    property bool completing: false

    readonly property bool placeholderVisible: edit.text.length === 0 && !edit.inputMethodComposing && !edit.activeFocus

    signal focusStateChanged(bool hasFocus)
    signal submitted
    signal upOnEmpty
    signal tabbed
    signal completionKey(int key)

    function forceActiveFocus() {
        edit.forceActiveFocus();
    }

    function getActiveFocus() {
        return edit.activeFocus;
    }

    // _complete hands a key to the open list of completions, when there is
    // one and the key is plain.
    function _complete(event) {
        if (!root.completing || (event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            return false;
        root.completionKey(event.key === Qt.Key_Enter ? Qt.Key_Return : event.key);
        event.accepted = true;
        return true;
    }

    function _onReturn(event) {
        if (root._complete(event))
            return;
        if (event.modifiers & Qt.ShiftModifier) {
            if (edit.selectedText !== "")
                edit.remove(edit.selectionStart, edit.selectionEnd);
            edit.insert(edit.cursorPosition, "\n");
            event.accepted = true;
            return;
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) {
            event.accepted = false;
            return;
        }
        root.submitted();
        event.accepted = true;
    }

    // The editor's own line pitch, so the cap falls between two lines rather
    // than through one.
    readonly property real _lineHeight: edit.lineCount > 0 ? edit.contentHeight / edit.lineCount : metrics.height

    width: Style.fieldDefaultWidth
    implicitHeight: Math.max(Style.fieldHeight, Math.min(edit.contentHeight, root._lineHeight * root.maxLines) + Style.spacingS * 2)
    height: implicitHeight
    radius: Style.cornerRadiusXS
    color: Style.foregroundColor(Style.chipSurface, !Style.isFloatingWindow(root))
    border.color: edit.activeFocus ? Style.primary : Style.outlineVariant
    border.width: edit.activeFocus ? Style.outlineWidthFocused : Style.outlineWidth

    FontMetrics {
        id: metrics
        font: edit.font
    }

    EditKeys {
        id: editKeys
    }

    DFlickable {
        id: scroll

        function ensureCursorVisible() {
            if (height <= 0)
                return;
            const r = edit.cursorRectangle;
            if (r.y < contentY)
                contentY = r.y;
            else if (r.y + r.height > contentY + height)
                contentY = r.y + r.height - height;
        }

        anchors.fill: parent
        anchors.leftMargin: Style.spacingM
        anchors.rightMargin: Style.spacingM
        anchors.topMargin: Style.spacingS
        anchors.bottomMargin: Style.spacingS
        clip: true
        contentWidth: width
        contentHeight: edit.height
        interactive: edit.contentHeight > height

        TextEdit {
            id: edit

            width: scroll.width
            height: Math.max(scroll.height, contentHeight)
            verticalAlignment: TextEdit.AlignVCenter
            activeFocusOnTab: root.enabled
            Accessible.name: root.placeholderText
            font.pixelSize: Style.fontSizeMedium
            font.family: Style.fontFamily
            font.weight: Style.fontWeight
            color: Style.surfaceText
            selectionColor: Style.selectedContainer
            selectedTextColor: Style.onSelectedContainer
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            selectByMouse: true
            cursorDelegate: DTextCursor {
                color: edit.color
                x: edit.cursorRectangle.x
                y: edit.cursorRectangle.y
                height: edit.cursorRectangle.height
                shown: edit.cursorVisible

                readonly property int editCursorPosition: edit.cursorPosition
                readonly property string editText: edit.text

                onEditCursorPositionChanged: resetBlink()
                onEditTextChanged: resetBlink()
            }

            // Ctrl+W and Ctrl+U first, and claimed before any shortcut of the
            // window's is asked about them.
            Keys.forwardTo: [editKeys].concat(root.keyForwardTargets)
            Keys.onShortcutOverride: event => {
                if (editKeys.claims(event))
                    event.accepted = true;
            }
            Keys.onReturnPressed: event => root._onReturn(event)
            Keys.onEnterPressed: event => root._onReturn(event)
            Keys.onDownPressed: event => {
                event.accepted = root._complete(event);
            }
            Keys.onTabPressed: event => {
                if (root._complete(event))
                    return;
                if (event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) {
                    event.accepted = false;
                    return;
                }
                root.tabbed();
                event.accepted = true;
            }
            Keys.onEscapePressed: event => {
                event.accepted = root._complete(event);
            }
            Keys.onUpPressed: event => {
                if (root._complete(event))
                    return;
                if (edit.text === "" && !(event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                    root.upOnEmpty();
                    event.accepted = true;
                    return;
                }
                event.accepted = false;
            }

            onActiveFocusChanged: root.focusStateChanged(activeFocus)
            onCursorRectangleChanged: scroll.ensureCursorVisible()

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.IBeamCursor
                acceptedButtons: Qt.NoButton
            }
        }
    }

    StyledText {
        anchors.fill: scroll
        verticalAlignment: Text.AlignVCenter
        text: root.placeholderText
        font: edit.font
        color: Style.onSurfaceVariant
        elide: Text.ElideRight
        visible: root.placeholderVisible
    }
}
