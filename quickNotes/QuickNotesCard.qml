pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import "view.js" as View
import "sync.js" as Sync

// Everything in the window: the tasks as lines stacked upwards from the
// field at the bottom, newest nearest to it, and every key.
//
// The field keeps the keyboard the whole time, so typing always types; the
// selected task is only a highlight that Ctrl+J/K walk up and down, and
// what Ctrl+Enter, Ctrl+Delete, Ctrl+E, Ctrl+O and Ctrl+Shift+C act on. The draft
// filters the list as you type. Enter saves it even when there are matches.
// Ctrl+E puts a task's text in the field and sets the draft aside for the edit.
//
// An Item of its own, apart from the layer-shell window around it, so the
// tests can drive it under qmltestrunner.
Rectangle {
    id: card

    property var service: null
    signal closeRequested

    readonly property bool keyboardReady: field.activeFocus

    // ------------------------------------------------------------- state
    property string selectedUid: ""
    // A task marked in this list stays visible until close or a list switch,
    // unless Ctrl+H is hiding completed tasks.
    property var keep: ({})
    property real nowMs: Date.now()
    property string undoText: ""
    readonly property bool undoActive: undoText !== ""

    // The task whose text is in the field to be changed, or "". Enter saves
    // the change, Esc leaves the task as it was; either way the field gets
    // back what was in it before.
    property string editUid: ""
    readonly property bool editing: editUid !== ""
    property string _editOriginal: ""
    property string _editTitle: ""
    property string _draftAside: ""

    // A word on what was just done -- "Copied …" -- for a moment.
    property string noteText: ""

    readonly property string query: editing ? "" : field.text.trim()
    readonly property bool searching: query !== ""
    readonly property var tagFilters: View.tagFilters(service ? service.tasks : [])
    property string activeTag: ""
    property bool hideCompleted: false
    readonly property bool loadingLists: !!service && service.syncing && !service.status.listCount
    property int pendingListStep: 0

    // The first sync after an upgrade may still be finding the other lists.
    onLoadingListsChanged: {
        if (!loadingLists && pendingListStep)
            Qt.callLater(finishListStep);
    }

    function finishListStep() {
        const delta = pendingListStep;
        pendingListStep = 0;
        if (delta && field.activeFocus && !editing && service?.status.listCount)
            stepList(delta);
    }

    // A sync or deletion can remove the last task with this tag.
    onTagFiltersChanged: {
        if (tagFilters.indexOf(activeTag) < 0)
            activeTag = "";
    }

    readonly property var rows: View.rows(service ? service.tasks : [], {
        query: query,
        tag: activeTag,
        hideCompleted: hideCompleted,
        nowMs: nowMs,
        keepDoneHours: service ? service.keepDoneHours : 24,
        keep: keep
    })
    readonly property int selectedIndex: {
        const uid = selectedUid;
        if (!uid)
            return -1;
        for (let i = 0; i < rows.length; i++) {
            if (rows[i].uid === uid)
                return i;
        }
        return -1;
    }
    readonly property int openCount: service ? service.tasks.filter(t => !t.completed).length : 0
    readonly property var syncLine: service ? View.syncLine(service.status, service.configured, nowMs) : {
        text: "",
        error: false
    }

    // Reopen with the draft intact and all tags in view.
    function opened() {
        // An edit is not a draft: closing leaves the task as it was.
        if (editing)
            leaveEdit();
        nowMs = Date.now();
        pendingListStep = 0;
        keep = ({});
        activeTag = "";
        selectedUid = query && rows.length ? rows[0].uid : "";
        undoText = "";
        field.forceActiveFocus();
        field.cursorPosition = field.length;
        Qt.callLater(positionSelection);
    }

    // ----------------------------------------------------------- actions

    // Keeps the selected row in view, or the newest rows when none is.
    function positionSelection() {
        if (selectedUid !== "" && selectedIndex < 0)
            selectedUid = "";
        if (selectedIndex >= 0)
            list.positionViewAtIndex(selectedIndex, ListView.Contain);
        else
            list.positionViewAtBeginning();
    }

    // +1 is up (older), -1 down; down from the bottom row is the field.
    function moveSelection(delta) {
        if (rows.length === 0)
            return;
        const i = selectedIndex + delta;
        if (i < 0) {
            selectedUid = "";
            list.positionViewAtBeginning();
            return;
        }
        const j = Math.min(i, rows.length - 1);
        selectedUid = rows[j].uid;
        list.positionViewAtIndex(j, ListView.Contain);
    }

    function select(uid) {
        selectedUid = uid;
        field.forceActiveFocus();
    }

    function submit() {
        // Leave the draft in place until the new destination is known.
        if (!service || pendingListStep || field.text.trim() === "")
            return;
        if (!service.add(field.text))
            return;
        // A filter doesn't assign a tag. Show the new task after saving.
        activeTag = "";
        field.text = "";
        selectedUid = "";
        Qt.callLater(positionSelection);
    }

    function newLine() {
        if (field.selectedText !== "")
            field.remove(field.selectionStart, field.selectionEnd);
        const pos = field.cursorPosition;
        field.insert(pos, "\n");
        field.cursorPosition = pos + 1;
    }

    function toggle(uid) {
        const r = rows.find(x => x.uid === uid);
        if (!r || !service)
            return;
        keep = Object.assign({}, keep, {
            [uid]: true
        });
        if (hideCompleted && !r.completed && uid === selectedUid) {
            const next = rows[selectedIndex + 1] || rows[selectedIndex - 1];
            selectedUid = next ? next.uid : "";
        }
        service.setDone(uid, !r.completed);
    }

    function stepList(delta) {
        if (!service)
            return;
        pendingListStep = 0;
        if (!service.stepList(delta)) {
            if (loadingLists) {
                pendingListStep = delta;
                return;
            }
            if (!service.configured)
                noteText = "Set up Nextcloud to switch lists";
            else if (service.status.listCount === 1)
                noteText = "Only one task list available · Ctrl+R refreshes lists";
            else
                noteText = "Task lists unavailable · Ctrl+R to refresh";
            noteTimer.restart();
            return;
        }
        // A task id, a tag and a pending undo belong to the old list.
        // Keep the draft and cursor so the next Enter saves it here.
        keep = ({});
        activeTag = "";
        undoTimer.stop();
        undoText = "";
        noteText = "";
        selectedUid = query && rows.length ? rows[0].uid : "";
        Qt.callLater(positionSelection);
    }

    // The selection moves to the row that takes the deleted one's place --
    // the one above it, or below when it was the top one.
    function remove(uid) {
        // Restoring the draft can change which rows are visible.
        if (uid === editUid)
            leaveEdit();
        const i = rows.findIndex(x => x.uid === uid);
        if (i < 0 || !service)
            return;
        const r = rows[i];
        const next = rows[i + 1] || rows[i - 1] || null;
        if (!service.remove(uid))
            return;
        undoText = r.summary || "(untitled)";
        undoTimer.restart();
        if (selectedUid === uid)
            selectedUid = next ? next.uid : "";
        Qt.callLater(positionSelection);
    }

    function undo() {
        const uid = service ? service.undoRemove() : "";
        undoText = "";
        undoTimer.stop();
        if (uid) {
            selectedUid = uid;
            Qt.callLater(positionSelection);
        }
    }

    // A task's title, and its notes on the lines after: what Ctrl+E puts in
    // the field and Ctrl+Shift+C on the clipboard.
    function taskText(t) {
        return (t.summary || "") + (t.description ? "\n" + t.description : "");
    }

    // The selected task -- or, with nothing selected, the newest, the one right
    // above the field: what Ctrl+E, Ctrl+O and Ctrl+Shift+C act on.
    function targetTask() {
        return rows[Math.max(0, selectedIndex)] || null;
    }

    function note(text) {
        noteText = text;
        noteTimer.restart();
    }

    // Ctrl+E: the selected task's text into the field, to change -- or, with
    // nothing selected, the newest task's, the one most likely just typed
    // wrong. What was in the field is set aside until the edit is over.
    function startEdit() {
        if (editing || !service)
            return;
        const r = targetTask();
        if (!r)
            return;
        pendingListStep = 0;
        _draftAside = field.text;
        keep = Object.assign({}, keep, {
            [r.uid]: true
        });
        // Stop filtering by the draft before putting in the task's text.
        editUid = r.uid;
        selectedUid = r.uid;
        _editTitle = r.summary || "(untitled)";
        _editOriginal = taskText(r);
        field.text = _editOriginal;
        field.cursorPosition = field.length;
        Qt.callLater(positionSelection);
    }

    // Enter while editing: the task takes the new text, unless nothing is
    // left of it or nothing changed.
    function saveEdit() {
        const text = field.text;
        if (service && text.trim() !== "" && text !== _editOriginal)
            service.edit(editUid, text);
        leaveEdit();
    }

    // Restore the draft. Keep the edited task selected if it still matches.
    function leaveEdit() {
        const uid = editUid;
        field.text = _draftAside;
        field.cursorPosition = field.length;
        editUid = "";
        _draftAside = "";
        _editOriginal = "";
        _editTitle = "";
        if (rows.some(r => r.uid === uid))
            selectedUid = uid;
        Qt.callLater(positionSelection);
    }

    // Ctrl+Shift+C: the task's text on the clipboard.
    function copyTask() {
        const r = targetTask();
        if (!service)
            return;
        if (!r) {
            note("No task to copy");
            return;
        }
        service.copy(taskText(r));
        note("Copied “" + (r.summary || "(untitled)") + "”");
    }

    // A link opens behind this window, so the window makes way for it --
    // unless a task is being edited, which closing would throw away.
    function openLink(url) {
        if (!service)
            return;
        service.openLink(url);
        if (editing) {
            note("Link opened behind this window");
            field.forceActiveFocus();
        } else {
            closeRequested();
        }
    }

    // Ctrl+O: the task's first link.
    function openTaskLink() {
        const r = targetTask();
        const url = r ? View.firstLink(r) : "";
        if (url)
            openLink(url);
        else
            note(r ? "No link in “" + (r.summary || "(untitled)") + "”" : "No task to open a link from");
    }

    function stepBack() {
        if (pendingListStep) {
            pendingListStep = 0;
        } else if (editing) {
            leaveEdit();
        } else if (activeTag) {
            activeTag = "";
        } else if (selectedUid !== "") {
            selectedUid = "";
            positionSelection();
        } else {
            closeRequested();
        }
    }

    function tagShortcut(event) {
        return event.modifiers === Qt.AltModifier && (event.key === Qt.Key_H || event.key === Qt.Key_L);
    }

    function listShortcut(event) {
        return event.modifiers === Qt.ControlModifier && (event.key === Qt.Key_H || event.key === Qt.Key_N || event.key === Qt.Key_P);
    }

    // Ctrl+O and Ctrl+Shift+C.
    function taskShortcut(event) {
        return (event.key === Qt.Key_O && event.modifiers === Qt.ControlModifier) || (event.key === Qt.Key_C && event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier));
    }

    function handleKey(event) {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (listShortcut(event)) {
            if (!editing) {
                if (event.key === Qt.Key_H)
                    hideCompleted = !hideCompleted;
                else
                    stepList(event.key === Qt.Key_N ? 1 : -1);
            }
            event.accepted = true;
            return;
        }
        if (tagShortcut(event)) {
            if (!editing) {
                const delta = event.key === Qt.Key_H ? -1 : 1;
                const count = tagFilters.length;
                activeTag = tagFilters[(tagFilters.indexOf(activeTag) + delta + count) % count];
            }
            event.accepted = true;
            return;
        }
        if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier))
            return;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (ctrl) {
                if (selectedIndex >= 0)
                    toggle(selectedUid);
            } else if (shift) {
                newLine();
            } else if (editing) {
                saveEdit();
            } else {
                submit();
            }
            event.accepted = true;
            return;
        }
        if (ctrl && !shift && event.key === Qt.Key_E) {
            startEdit();
            event.accepted = true;
            return;
        }
        // Ctrl+Shift+C, not Ctrl+C: that one copies what is selected in the
        // field, as ever.
        if (taskShortcut(event)) {
            if (event.key === Qt.Key_C)
                copyTask();
            else
                openTaskLink();
            event.accepted = true;
            return;
        }
        if (ctrl && (event.key === Qt.Key_J || event.key === Qt.Key_K)) {
            moveSelection(event.key === Qt.Key_K ? 1 : -1);
            event.accepted = true;
            return;
        }
        // With no task selected, Ctrl+Delete is the field's own: delete
        // the next word.
        if (ctrl && event.key === Qt.Key_Delete && selectedIndex >= 0) {
            remove(selectedUid);
            event.accepted = true;
            return;
        }
        // Only while "Ctrl+Z brings it back" is showing; otherwise it is the
        // field's own undo.
        if (ctrl && !shift && event.key === Qt.Key_Z && undoActive) {
            undo();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_R) {
            if (service)
                service.syncNow();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Escape) {
            stepBack();
            event.accepted = true;
            return;
        }
        // Arrows walk the list too, but only when there is no text in the
        // field for them to move through.
        if (!ctrl && field.text === "" && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
            moveSelection(event.key === Qt.Key_Up ? 1 : -1);
            event.accepted = true;
        }
    }

    // The list's model is the row count, so a task changing in place --
    // marked done, synced -- keeps the scroll where it was; only a row
    // coming or going rebuilds it, and then the selection is found again.
    property int _rowCount: 0
    property string _lastQuery: ""
    property string _lastTag: ""

    onRowsChanged: {
        // The task being edited went -- deleted here, or on the server --
        // and the edit with it.
        if (editing && service && !service.tasks.some(t => t.uid === editUid))
            leaveEdit();
        // Pick from the new rows, even when two filters have the same number
        // of matches. A timer or sync should leave a manual selection alone.
        const filtered = query !== _lastQuery || activeTag !== _lastTag;
        _lastQuery = query;
        _lastTag = activeTag;
        const firstResults = _rowCount === 0 && rows.length > 0;
        const hiddenSelection = hideCompleted && selectedUid && selectedIndex < 0;
        if (!editing && (filtered || firstResults || hiddenSelection))
            selectedUid = query && rows.length ? rows[0].uid : "";
        if (!filtered && rows.length === _rowCount)
            return;
        _rowCount = rows.length;
        Qt.callLater(positionSelection);
    }

    Timer {
        interval: 30000
        repeat: true
        running: card.visible
        onTriggered: card.nowMs = Date.now()
    }

    Timer {
        id: undoTimer

        interval: Sync.UNDO_MS
        onTriggered: card.undoText = ""
    }

    Timer {
        id: noteTimer

        interval: 2500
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

    // A click anywhere on the card is not a click outside it, and gives the
    // keyboard back to the field.
    MouseArea {
        anchors.fill: parent
        onClicked: field.forceActiveFocus()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.spacingL
        spacing: Theme.spacingM

        // -------------------------------------------------------- header
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spacingM

            DankIcon {
                name: "edit_note"
                size: 26
                color: Theme.primary
                Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Row {
                    id: heading

                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    spacing: Theme.spacingS

                    StyledText {
                        id: title

                        text: "Quick Notes"
                        font.pixelSize: Theme.fontSizeLarge + 2
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        height: listChip.implicitHeight + 4
                        width: Math.max(0, Math.min(listChip.implicitWidth + Theme.spacingS * 2, heading.width - title.width - heading.spacing))
                        radius: height / 2
                        color: Theme.surfaceContainerHigh

                        StyledText {
                            id: listChip

                            readonly property var status: card.service?.status
                            readonly property string position: status?.listCount > 1 && status.listIndex >= 0 ? (status.listIndex + 1) + "/" + status.listCount + " · " : ""

                            anchors.centerIn: parent
                            width: Math.max(0, parent.width - Theme.spacingS * 2)
                            text: position + (card.service ? card.service.listTitle : "main") + " · " + card.openCount + " open" + (card.hideCompleted ? " · done hidden" : "")
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                        }
                    }
                }

                StyledText {
                    readonly property bool plainSync: !card.editing && card.noteText === "" && !card.undoActive

                    Layout.fillWidth: true
                    text: {
                        if (card.editing)
                            return "Editing “" + card._editTitle + "” — Enter saves it, Esc leaves it as it was";
                        if (card.pendingListStep)
                            return "Finding task lists… Wait to save or press Esc to stay here";
                        if (card.noteText)
                            return card.noteText;
                        if (card.undoActive)
                            return "Deleted “" + card.undoText + "” — Ctrl+Z brings it back";
                        return card.syncLine.text;
                    }
                    color: card.editing ? Theme.primary : plainSync && card.syncLine.error ? Theme.error : Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                    elide: Text.ElideRight
                }
            }

            DankSpinner {
                visible: card.service ? card.service.syncing : false
                running: visible
                size: 16
                Layout.alignment: Qt.AlignVCenter
            }

            DankActionButton {
                iconName: "sync"
                iconSize: 18
                Layout.alignment: Qt.AlignVCenter
                onClicked: {
                    if (card.service)
                        card.service.syncNow();
                    field.forceActiveFocus();
                }
            }

            DankActionButton {
                iconName: "close"
                iconSize: 20
                Layout.alignment: Qt.AlignVCenter
                onClicked: card.closeRequested()
            }
        }

        // All tags stay available while typing, even with no matches.
        ListView {
            id: tagBar

            objectName: "tagBar"
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.fontSizeSmall + Theme.spacingM
            visible: count > 1
            enabled: !card.editing
            orientation: ListView.Horizontal
            spacing: Theme.spacingXS
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            model: card.tagFilters
            currentIndex: card.tagFilters.indexOf(card.activeTag)

            delegate: TagChip {
                id: filterChip

                required property string modelData

                width: Math.min(implicitWidth, tagBar.width)
                height: tagBar.height
                label: modelData || "All"
                active: modelData === card.activeTag

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        card.activeTag = filterChip.modelData;
                        field.forceActiveFocus();
                    }
                }
            }
        }

        // --------------------------------------------------------- tasks
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: list

                objectName: "taskList"
                anchors.fill: parent
                clip: true
                verticalLayoutDirection: ListView.BottomToTop
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                keyNavigationEnabled: false
                model: card.rows.length

                delegate: TaskRow {
                    required property int index

                    width: list.width
                    task: card.rows[index] || null
                    selected: index === card.selectedIndex
                    editing: !!task && task.uid === card.editUid
                    nowMs: card.nowMs
                    onSelectRequested: card.select(task.uid)
                    onToggleRequested: {
                        card.select(task.uid);
                        card.toggle(task.uid);
                    }
                    onLinkRequested: url => card.openLink(url)
                    // DMS buttons take the keyboard when clicked; it goes
                    // straight back to the field.
                    onDeleteRequested: {
                        card.remove(task.uid);
                        field.forceActiveFocus();
                    }
                }
            }

            StyledText {
                anchors.centerIn: parent
                width: parent.width - Theme.spacingL * 2
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: card.rows.length === 0
                text: card.searching ? "No matches. Press Enter to save a new task." : card.activeTag ? "No visible tasks with this tag." : "Nothing to do. Type a task below and press Enter."
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeMedium
            }
        }

        // --------------------------------------------------------- field
        Rectangle {
            id: inputBox

            readonly property real lineHeight: Math.ceil(field.font.pixelSize * 1.4)

            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(Math.max(field.contentHeight, lineHeight), lineHeight * 6) + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHigh
            border.color: field.activeFocus ? Theme.primary : Theme.outlineMedium
            border.width: field.activeFocus ? 2 : 1

            DankIcon {
                id: fieldIcon

                name: card.editing ? "edit" : "add"
                size: 20
                color: card.editing || card.searching ? Theme.primary : Theme.surfaceVariantText
                anchors.left: parent.left
                anchors.leftMargin: Theme.spacingM
                anchors.top: parent.top
                anchors.topMargin: Theme.spacingM + (inputBox.lineHeight - size) / 2
            }

            StyledText {
                id: matchCount

                anchors.right: parent.right
                anchors.rightMargin: Theme.spacingM
                anchors.top: parent.top
                anchors.topMargin: Theme.spacingM + (inputBox.lineHeight - implicitHeight) / 2
                visible: card.searching || card.activeTag !== ""
                width: visible ? implicitWidth : 0
                text: card.rows.length + (card.rows.length === 1 ? " match" : " matches")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }

            Flickable {
                id: fieldFlick

                // Keeps the cursor in sight once the text is taller than
                // the box.
                function follow(r) {
                    if (contentY >= r.y)
                        contentY = r.y;
                    else if (contentY + height <= r.y + r.height)
                        contentY = r.y + r.height - height;
                }

                anchors.left: fieldIcon.right
                anchors.leftMargin: Theme.spacingS
                anchors.right: matchCount.left
                anchors.rightMargin: matchCount.visible ? Theme.spacingS : 0
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: Theme.spacingM
                anchors.bottomMargin: Theme.spacingM
                contentWidth: width
                contentHeight: field.contentHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height

                TextEdit {
                    id: field

                    objectName: "field"
                    width: fieldFlick.width
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    font.pixelSize: Theme.fontSizeMedium
                    font.family: Theme.fontFamily
                    color: Theme.surfaceText
                    selectionColor: Theme.withAlpha(Theme.primary, 0.35)
                    selectedTextColor: Theme.surfaceText
                    selectByMouse: true
                    focus: true
                    onCursorRectangleChanged: fieldFlick.follow(cursorRectangle)
                    // Ctrl+W and Ctrl+U before anything else, and claimed
                    // before any shortcut of the window's is asked.
                    Keys.forwardTo: [editKeys]
                    Keys.onShortcutOverride: event => {
                        if (editKeys.claims(event) || card.tagShortcut(event) || card.listShortcut(event) || card.taskShortcut(event))
                            event.accepted = true;
                    }
                    Keys.onPressed: event => card.handleKey(event)
                }
            }

            StyledText {
                anchors.left: fieldFlick.left
                anchors.right: fieldFlick.right
                anchors.top: fieldFlick.top
                visible: field.text === "" && !field.preeditText
                text: card.editing ? "The task's title, and its notes on the lines after — Esc leaves it as it was" : "Type to search · Enter saves a new task"
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceVariantText
                elide: Text.ElideRight
            }
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: card.editing ? "Enter save the change · Shift+Enter new line · Ctrl+W/U delete a word / all · Esc leave it as it was" : "Enter save · Shift+Enter new line · Ctrl+J/K move · Ctrl+N/P lists · Ctrl+H " + (card.hideCompleted ? "show done" : "hide done") + (tagBar.visible ? " · Alt+H/L tags" : "") + " · Ctrl+Enter done · Ctrl+E edit · Ctrl+O open link · Ctrl+Shift+C copy · Ctrl+Del delete · Ctrl+R sync · Esc close"
            font.pixelSize: Theme.fontSizeSmall - 1
            color: Theme.surfaceVariantText
            opacity: 0.8
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }
    }
}
