import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "emoji.js" as Emoji
import "mentions.js" as Mentions

// The message input.
//
// Attachments arrive by pasting: Ctrl+V in the text field writes whatever the
// clipboard holds to a file and stages it with a preview. There is no file
// browser button -- opening one from a popout put the dialog behind the window,
// where it could not be reached without closing the chat first.
//
// Taking that key is most of the work, and why pasteKeys below exists: a
// focused text field answers for the paste shortcut before the shortcut system
// is consulted, so nothing outside the field can be given it.
//
// Staged rather than sent on paste: you can add several, see what you picked,
// remove a mistake, and write a caption before anything leaves.
Item {
    id: root

    // The chat core, handed down from the plugin daemon. It was a shell
    // singleton before this became a plugin, which is why it used to be
    // reachable from anywhere without being passed.
    //
    // Deliberately not called "chat": several of these components already use
    // that name for the conversation being shown, which is a different thing.
    required property var chatCore

    property var replyTarget: null

    // The message of ours being edited, or null. Its text is put in the field
    // to be changed, and Enter replaces it rather than sending a new message.
    property var editTarget: null

    // Whether the window or popout this composer is in is the one on screen.
    //
    // There are two composers -- the window keeps one loaded for good, and the
    // popout makes one each time it opens -- and both follow the one open
    // conversation. Only the one on screen is being typed into, so only it
    // saves and restores drafts; the other would otherwise write back whatever
    // stale text it was left holding.
    property bool onScreen: true

    signal sent
    signal replyCleared
    signal editCleared

    // Up was pressed with nothing typed: go back and edit the last message.
    signal editLastRequested

    // Tab in the field, with no mention being picked.
    signal tabbed

    // The emoji button was pressed.
    signal emojiRequested

    // What was in the field when editing began, put back when it ends -- a
    // half-written message is not lost to a quick correction of the last one.
    property var _stash: null

    onEditTargetChanged: {
        if (root.editTarget) {
            if (root._stash === null)
                root._stash = {
                    "text": input.text,
                    "staged": root.staged.slice()
                };
            root._restoringDraft = true;
            input.text = root.editTarget.text || "";
            input.cursorPosition = input.text.length;
            root._restoringDraft = false;
            root._setAsideMention();
            root.staged = [];
            root.takeFocus();
            return;
        }
        if (root._stash !== null) {
            root._restoringDraft = true;
            input.text = root._stash.text;
            input.cursorPosition = input.text.length;
            root._restoringDraft = false;
            root._setAsideMention();
            root.staged = root._stash.staged;
            root._stash = null;
        }
    }

    // The conversation this composer's text belongs to, and so the one its
    // draft is filed under. Followed with a delay of one turn, because opening
    // a conversation sets the provider and the chat id one after the other,
    // and the moment in between names a conversation that does not exist.
    readonly property string _conversationKey: root.chatCore.activeProvider + " " + root.chatCore.activeChatId
    property string _draftProvider: ""
    property string _draftChatId: ""
    property bool _restoringDraft: false

    on_ConversationKeyChanged: Qt.callLater(root._followConversation)

    onOnScreenChanged: {
        if (root.onScreen)
            root._loadDraft();
        else
            root._saveDraft();
    }

    Component.onCompleted: {
        if (root.onScreen)
            root._loadDraft();
    }

    // Anything half-written goes with a popout that closes, into its
    // conversation's draft.
    Component.onDestruction: {
        if (root.onScreen)
            root._saveDraft();
    }

    // _followConversation files what was typed under the conversation it was
    // typed in, and brings back what was left in the one now open.
    //
    // Without it the text stayed in the field when the conversation changed,
    // and Enter sent a message meant for one person to another -- along with
    // any attachment staged for the first.
    function _followConversation() {
        if (!root.onScreen)
            return;
        if (root.chatCore.activeProvider === root._draftProvider && root.chatCore.activeChatId === root._draftChatId)
            return;
        root._saveDraft();
        root._loadDraft();
    }

    function _saveDraft() {
        if (root._draftChatId === "")
            return;
        // While editing, the field holds the message being corrected; the
        // draft is what was set aside for it.
        if (root._stash !== null) {
            root.chatCore.saveDraft(root._draftProvider, root._draftChatId, root._stash.text, root._stash.staged);
            return;
        }
        root.chatCore.saveDraft(root._draftProvider, root._draftChatId, input.text, root.staged);
    }

    function _loadDraft() {
        root._draftProvider = root.chatCore.activeProvider;
        root._draftChatId = root.chatCore.activeChatId;

        const draft = root.chatCore.draftFor(root._draftProvider, root._draftChatId);
        // Put back as it was, not read again as typing: a draft ending in a
        // path and a space would otherwise be attached all over again.
        root._restoringDraft = true;
        input.text = draft ? draft.text : "";
        input.cursorPosition = input.text.length;
        root._restoringDraft = false;
        root._setAsideMention();
        root.staged = draft ? draft.staged.slice() : [];
    }

    // _restoreUnsent puts back what did not go.
    //
    // Into the field, when this is still the conversation on screen and
    // nothing has been typed since; otherwise into that conversation's draft,
    // so a message is never simply lost because the network was.
    function _restoreUnsent(provider, chatId, text, files) {
        const here = root.onScreen && provider === root._draftProvider && chatId === root._draftChatId;
        if (here && input.text === "" && !root.hasStaged) {
            root._restoringDraft = true;
            input.text = text;
            input.cursorPosition = text.length;
            root._restoringDraft = false;
            root._setAsideMention();
            root.staged = files;
            return;
        }
        if (!root.chatCore.draftFor(provider, chatId))
            root.chatCore.saveDraft(provider, chatId, text, files);
    }

    readonly property bool canSend: root.chatCore.activeSupports("send")
    readonly property bool canAttach: root.chatCore.activeSupports("media")

    // Whether the text field itself holds the keyboard.
    //
    // Reported rather than assumed: the conversation puts focus back the moment
    // anything takes it away from here, and it cannot ask a text field whose
    // own input is private to it. Every key in a chat is designed around this
    // field having focus, so losing it quietly is the worst thing that can
    // happen to the window.
    property bool fieldFocused: false

    // Absolute paths waiting to be sent with the next message.
    property var staged: []
    property bool pasting: false

    readonly property bool hasStaged: staged.length > 0

    // ------------------------------------------------------------ mentions
    //
    // "@" at the start of a word offers the people in the conversation, in a
    // list over the field; the arrows move through it, Enter or Tab picks, and
    // Escape puts it away. Picking writes "@Name" into the field, and the
    // message goes out with the name as a mention its service knows -- see
    // mentions.js and ChatCore.withMentions.

    // The mention being typed at the cursor: { start, query }, or null.
    property var _mention: null

    // The "@" whose picker was answered -- by a pick, or by Escape -- so it
    // does not open again while the rest of the sentence is typed after it.
    property int _mentionSetAside: -1

    property int mentionIndex: 0

    readonly property var mentionCandidates: root._mention ? Mentions.candidates(root.chatCore.mentionPool(), root._mention.query, 6) : []

    // Whether the picker is open, which is when the field's keys are its.
    readonly property bool completing: root.mentionCandidates.length > 0

    onMentionCandidatesChanged: {
        if (root.mentionIndex >= root.mentionCandidates.length)
            root.mentionIndex = 0;
    }

    function _updateMention() {
        const found = Mentions.queryAt(input.text, input.cursorPosition);
        if (!found) {
            root._mention = null;
            root._mentionSetAside = -1;
            return;
        }
        if (found.start === root._mentionSetAside) {
            root._mention = null;
            return;
        }
        // A new "@": who is in the conversation is asked again, so the list
        // is current; until it answers, what is already known is offered.
        if (!root._mention || root._mention.start !== found.start) {
            root.mentionIndex = 0;
            root.chatCore.loadMembers(root.chatCore.activeProvider, root.chatCore.activeChatId);
        }
        root._mention = found;
    }

    // chooseMention puts the person picked in place of what was typed after
    // the "@", with a space after them to carry on writing.
    function chooseMention(index) {
        const mention = root._mention;
        const person = root.mentionCandidates[index];
        if (!mention || !person)
            return;
        const inserted = Mentions.insertion(person, root.chatCore.mentionPool()) + " ";
        const before = input.text.slice(0, mention.start);
        const after = input.text.slice(input.cursorPosition).replace(/^ /, "");
        root._mentionSetAside = mention.start;
        root._mention = null;
        input.text = before + inserted + after;
        input.cursorPosition = before.length + inserted.length;
    }

    // _setAsideMention keeps the picker shut over text that was put back
    // rather than typed -- a draft, a message to edit -- even when it ends in
    // a name after "@".
    function _setAsideMention() {
        const found = Mentions.queryAt(input.text, input.cursorPosition);
        root._mentionSetAside = found ? found.start : -1;
        root._mention = null;
    }

    function _onMentionKey(key) {
        const count = root.mentionCandidates.length;
        switch (key) {
        case Qt.Key_Up:
            root.mentionIndex = (root.mentionIndex - 1 + count) % count;
            break;
        case Qt.Key_Down:
            root.mentionIndex = (root.mentionIndex + 1) % count;
            break;
        case Qt.Key_Tab:
        case Qt.Key_Return:
            root.chooseMention(root.mentionIndex);
            break;
        case Qt.Key_Escape:
            if (root._mention)
                root._mentionSetAside = root._mention.start;
            root._mention = null;
            break;
        }
    }

    height: editBar.height + replyBar.height + stagedStrip.height + inputRow.height + Theme.spacingS * 2 + (editBar.visible ? Theme.spacingXS : 0) + (replyBar.visible ? Theme.spacingXS : 0) + (stagedStrip.visible ? Theme.spacingXS : 0)

    function stage(path) {
        if (!path)
            return;
        // An edit changes words; a file is a message of its own.
        if (root.editTarget)
            return;
        const clean = String(path).replace("file://", "").trim();
        if (clean === "")
            return;
        // Staging the same file twice is never intended.
        if (root.staged.indexOf(clean) !== -1)
            return;
        root.staged = root.staged.concat([clean]);
    }

    function unstage(index) {
        const next = root.staged.slice();
        next.splice(index, 1);
        root.staged = next;
    }

    function clearStaged() {
        root.staged = [];
    }

    function send() {
        const text = input.text.trim();
        if (!root.canSend)
            return;

        if (root.editTarget) {
            const target = root.editTarget;
            // Emptying a message is deleting it, which has its own key and
            // its own confirmation; and unchanged is no edit at all.
            if (text !== "" && text !== (target.text || "").trim())
                root.chatCore.editMessage(target.id, text, null);
            root.editCleared();
            return;
        }

        if (text === "" && !root.hasStaged)
            return;

        // Remembered as they are now, so a send that fails can be put back
        // where it came from even if the conversation has changed since.
        const provider = root.chatCore.activeProvider;
        const chatId = root.chatCore.activeChatId;
        const typed = input.text;
        const files = root.staged.slice();
        const replyTo = root.replyTarget ? root.replyTarget.id : "";
        const putBack = ok => {
            if (!ok)
                root._restoreUnsent(provider, chatId, typed, files);
        };

        if (files.length > 0) {
            // One send carrying every attachment plus the caption, so they
            // arrive as one message rather than a burst -- and the reply with
            // them, which used to be dropped whenever something was attached.
            root.chatCore.sendFiles(files, text, replyTo, putBack);
            root.clearStaged();
        } else {
            root.chatCore.sendText(text, replyTo, putBack);
        }

        input.text = "";
        root.sent();
    }

    function takeFocus() {
        // A field nobody can type into is not worth focusing, and taking the
        // keyboard to it would strand every key that still works.
        if (!root.canSend)
            return;
        input.forceActiveFocus();
    }

    // releaseFocus gives the keyboard up, for when this is no longer on screen.
    //
    // An invisible text field keeps active focus in Qt Quick, which is the
    // quiet half of a focus bug: whatever replaced the conversation looks
    // focused, and every key typed at it lands in a message nobody can see.
    function releaseFocus() {
        input.setFocus(false);
    }

    // paste handles the clipboard itself, for both media and text.
    //
    // The text field's own paste cannot be extended -- it knows about text and
    // nothing else -- so the whole job is done here instead, which is why this
    // reads the text as well and inserts it by hand.
    function paste() {
        if (root.pasting)
            return;
        root.pasting = true;

        // One pass over the clipboard, in the order that matters:
        //
        //   1. a copied file, which a file manager offers as text/uri-list
        //   2. raw media bytes, as a screenshot tool offers
        //   3. text
        //
        // uri-list comes first because copying a file in a file manager also
        // offers its name as text, and attaching the file is what was meant.
        const script = `
types=$(wl-paste --list-types 2>/dev/null)

# A file copied in a file manager, which offers its name as text as well.
# Only file:// entries: a browser offers a uri-list for an ordinary web link
# too, and that is text somebody meant to paste, not an attachment.
if printf '%s\\n' "$types" | grep -qx 'text/uri-list'; then
  uris=$(wl-paste --type text/uri-list 2>/dev/null | tr -d '\\r' | grep '^file://')
  if [ -n "$uris" ]; then
    printf '%s\\n' "$uris" | while IFS= read -r u; do
      printf 'FILE:%s\\n' "\${u#file://}"
    done
    exit 0
  fi
fi

# Raw bytes, as a screenshot tool or a browser's "copy image" offers.
media=$(printf '%s\\n' "$types" | grep -E '^(image|video|audio)/' | head -1)

# Some applications put their own document format on the clipboard beside the
# text they copied. That is worth writing to a file only when there is no text
# with it -- otherwise copying a sentence out of a word processor would arrive
# here as an attachment nobody asked for.
if [ -z "$media" ] && ! printf '%s\\n' "$types" | grep -q '^text/plain'; then
  media=$(printf '%s\\n' "$types" | grep -E '^application/' | head -1)
fi

if [ -n "$media" ]; then
  ext=\${media##*/}
  ext=\${ext%%;*}
  case "$ext" in jpeg) ext=jpg ;; svg+xml) ext=svg ;; esac
  f=$(mktemp "\${XDG_RUNTIME_DIR:-/tmp}/dms-chat-paste-XXXXXX.$ext")
  wl-paste --type "$media" > "$f" 2>/dev/null
  if [ -s "$f" ]; then printf 'FILE:%s\\n' "$f"; exit 0; fi
  rm -f "$f"
fi

printf 'TEXT:%s' "$(wl-paste --no-newline 2>/dev/null)"
`;

        Proc.runCommand("chat.paste", ["sh", "-c", script], (stdout, exitCode) => {
            root.pasting = false;

            const out = stdout || "";

            // Several files can be copied at once, so every FILE line counts.
            if (out.startsWith("FILE:")) {
                if (!root.canAttach) {
                    ToastService.showWarning(I18n.tr("Cannot attach"), I18n.tr("This provider does not accept attachments."));
                    return;
                }

                const lines = out.split("\n");
                for (let i = 0; i < lines.length; i++) {
                    if (lines[i].startsWith("FILE:"))
                        root.stage(decodeURIComponent(lines[i].slice(5).trim()));
                }
                return;
            }

            if (out.startsWith("TEXT:")) {
                const pasted = out.slice(5);
                if (pasted === "")
                    return;

                // A pasted path is almost certainly meant as an attachment, not
                // as a line of text about a file.
                if (root.canAttach && root.looksLikePath(pasted)) {
                    root.stageIfFile(pasted);
                    return;
                }
                root.insertText(pasted);
            }
        });
    }

    // insertText puts text at the cursor, since the paste is handled here
    // rather than by the field.
    function insertText(text) {
        const at = input.cursorPosition;
        const before = input.text.slice(0, at);
        const after = input.text.slice(at);
        input.text = before + text + after;
        input.cursorPosition = at + text.length;
    }

    function looksLikePath(text) {
        const trimmed = text.trim();
        if (trimmed === "" || trimmed.indexOf("\n") !== -1)
            return false;
        return trimmed.startsWith("/") || trimmed.startsWith("~/") || trimmed.startsWith("file://");
    }

    // stageIfFile attaches a path only once it is confirmed to exist, so a
    // sentence that happens to start with a slash is still just text.
    function stageIfFile(text, onMissing) {
        const path = text.trim().replace("file://", "");

        Proc.runCommand("chat.checkPath", ["test", "-f", path], (stdout, exitCode) => {
            if (exitCode === 0) {
                root.stage(path);
                if (onMissing)
                    onMissing(true);
                return;
            }
            if (onMissing)
                onMissing(false);
            else
                root.insertText(text);
        });
    }

    // Where Ctrl+V is caught.
    //
    // Not a Shortcut, the way the conversation's other keys are: Qt asks the
    // focused item first, an editable text field says yes to paste, and the
    // shortcut is then never fired -- what happened instead was the field's own
    // paste, which is fine for text and does nothing whatsoever for an image.
    // A text field hands modified keys to its forward targets before acting on
    // them, so this is the one place that comes first.
    Item {
        id: pasteKeys

        Keys.onPressed: event => {
            if (event.key !== Qt.Key_V || !(event.modifiers & Qt.ControlModifier))
                return;
            root.paste();
            event.accepted = true;
        }
    }

    // Over the messages, just above the field, rather than inside the
    // composer: it would push the field up as it opened.
    ChatMentionPicker {
        anchors.bottom: parent.top
        anchors.bottomMargin: Theme.spacingXS
        x: Theme.spacingS
        width: Math.min(380, input.width)
        z: 10
        visible: root.completing
        people: root.mentionCandidates
        highlighted: root.mentionIndex

        onPicked: index => root.chooseMention(index)
        onPointed: index => root.mentionIndex = index
    }

    Column {
        anchors.fill: parent
        anchors.margins: Theme.spacingS
        spacing: Theme.spacingXS

        // What is being edited, with a way out of it.
        StyledRect {
            id: editBar
            width: parent.width
            height: root.editTarget ? editRow.implicitHeight + Theme.spacingS : 0
            visible: root.editTarget !== null
            radius: Theme.cornerRadius / 2
            color: Theme.withAlpha(Theme.primary, 0.1)

            Row {
                id: editRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Theme.spacingS
                spacing: Theme.spacingS

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "edit"
                    size: Theme.fontSizeMedium
                    color: Theme.primary
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Theme.fontSizeMedium - 32 - Theme.spacingS * 2
                    text: root.editTarget ? I18n.tr("Editing: %1").arg(root.chatCore.previewText(root.editTarget.text, root.editTarget.provider ?? root.chatCore.activeProvider)) : ""
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    elide: Text.ElideRight
                }

                DActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: 24
                    iconSize: Theme.fontSizeSmall
                    iconName: "close"
                    iconColor: Theme.surfaceVariantText
                    tooltipText: I18n.tr("Stop editing")
                    onClicked: root.editCleared()
                }
            }
        }

        // What is being replied to, with a way out of it.
        StyledRect {
            id: replyBar
            width: parent.width
            height: root.replyTarget ? replyRow.implicitHeight + Theme.spacingS : 0
            visible: root.replyTarget !== null
            radius: Theme.cornerRadius / 2
            color: Theme.withAlpha(Theme.primary, 0.1)

            Row {
                id: replyRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Theme.spacingS
                spacing: Theme.spacingS

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "reply"
                    size: Theme.fontSizeMedium
                    color: Theme.primary
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Theme.fontSizeMedium - 32 - Theme.spacingS * 2
                    text: root.replyTarget ? (root.replyTarget.text ? root.chatCore.previewText(root.replyTarget.text, root.replyTarget.provider ?? root.chatCore.activeProvider) : I18n.tr("Attachment")) : ""
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    elide: Text.ElideRight
                }

                DActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: 24
                    iconSize: Theme.fontSizeSmall
                    iconName: "close"
                    iconColor: Theme.surfaceVariantText
                    onClicked: root.replyCleared()
                }
            }
        }

        // ------------------------------------------------------ staged files

        // The review step: what will be sent, and a way to drop any of it.
        Flickable {
            id: stagedStrip
            width: parent.width
            height: root.hasStaged ? 76 : 0
            visible: root.hasStaged
            clip: true
            contentWidth: stagedRow.width
            flickableDirection: Flickable.HorizontalFlick

            Row {
                id: stagedRow
                height: parent.height
                spacing: Theme.spacingS

                Repeater {
                    model: root.staged

                    StyledRect {
                        id: chip

                        required property string modelData
                        required property int index

                        readonly property bool isImage: /\.(png|jpe?g|gif|webp|bmp)$/i.test(modelData)
                        readonly property string fileName: modelData.split("/").pop()

                        width: 72
                        height: 72
                        radius: Theme.cornerRadius / 2
                        color: Theme.withAlpha(Theme.surfaceVariantText, 0.12)

                        Image {
                            anchors.fill: parent
                            anchors.margins: 2
                            visible: chip.isImage && status === Image.Ready
                            source: chip.isImage ? "file://" + chip.modelData : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 144
                            sourceSize.height: 144
                        }

                        Column {
                            anchors.centerIn: parent
                            width: parent.width - Theme.spacingXS * 2
                            spacing: 2
                            visible: !chip.isImage

                            DIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                name: "draft"
                                size: Theme.iconSize
                                color: Theme.surfaceVariantText
                            }

                            StyledText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: chip.fileName
                                font.pixelSize: Theme.fontSizeSmall - 1
                                color: Theme.surfaceVariantText
                                elide: Text.ElideMiddle
                            }
                        }

                        DActionButton {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            buttonSize: 20
                            iconSize: Theme.fontSizeSmall - 2
                            iconName: "close"
                            iconColor: Theme.surfaceText
                            backgroundColor: Theme.withAlpha(Theme.surfaceContainer, 0.85)
                            onClicked: root.unstage(chip.index)
                        }
                    }
                }
            }
        }

        Row {
            id: inputRow
            width: parent.width
            spacing: Theme.spacingS

            // Multi-line, for Markdown's code blocks and lists: Enter sends,
            // Shift+Enter starts a new line (see ComposerField.qml).
            ComposerField {
                id: input
                anchors.bottom: parent.bottom
                width: parent.width - 36 * 2 - Theme.spacingS * 2
                enabled: root.canSend
                keyForwardTargets: [pasteKeys]
                completing: root.completing
                onSubmitted: root.send()
                onUpOnEmpty: root.editLastRequested()
                onTabbed: root.tabbed()
                onCompletionKey: key => root._onMentionKey(key)

                // Where the cursor is decides whether a mention is being
                // typed; once a turn, after the text and the cursor have both
                // moved.
                onCursorPositionChanged: Qt.callLater(root._updateMention)

                onFocusStateChanged: hasFocus => root.fieldFocused = hasFocus

                placeholderText: {
                    if (!root.canSend)
                        return I18n.tr("This provider cannot send messages");
                    if (root.editTarget)
                        return I18n.tr("Edit your message");
                    if (root.hasStaged)
                        return I18n.tr("Add a caption");
                    return root.canAttach ? I18n.tr("Message, or paste an image") : I18n.tr("Message");
                }

                // Typing or pasting a path and pressing space attaches it,
                // which is how a file manager's "copy path" ends up here.
                onTextChanged: {
                    Qt.callLater(root._updateMention);

                    // A :shortcode: just finished becomes its emoji, the way
                    // Element, Slack and GitHub do it. Not in a draft put
                    // back, which is text as it was left.
                    if (!root._restoringDraft && !root.pasting) {
                        const swapped = Emoji.replaceShortcodeAt(input.text, input.cursorPosition);
                        if (swapped) {
                            input.text = swapped.text;
                            input.cursorPosition = swapped.cursor;
                            return;
                        }
                    }

                    // Said to the conversation when the provider passes it on:
                    // typing, and later stopping. Not for a draft put back, and
                    // not for correcting a message already sent.
                    if (!root._restoringDraft && !root.editTarget && root.onScreen)
                        root.chatCore.noteTyping(input.text);

                    if (!root.canAttach || root.pasting || root._restoringDraft || root.editTarget)
                        return;
                    if (!input.text.endsWith(" "))
                        return;

                    const candidate = input.text.trim();
                    if (!root.looksLikePath(candidate))
                        return;

                    root.pasting = true;
                    root.stageIfFile(candidate, found => {
                        root.pasting = false;
                        // Only clear the field once the file turned out to be
                        // real; otherwise the text was just text.
                        if (found)
                            input.text = "";
                    });
                }
            }

            // At the bottom, beside the line being typed, as the field grows.
            DActionButton {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Math.max(0, (Theme.fieldHeight - 36) / 2)
                buttonSize: 36
                iconName: "mood"
                iconColor: Theme.surfaceVariantText
                enabled: root.canSend
                tooltipText: I18n.tr("Emoji (Ctrl+.)")
                onClicked: root.emojiRequested()
            }

            DActionButton {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Math.max(0, (Theme.fieldHeight - 36) / 2)
                buttonSize: 36
                iconName: root.pasting ? "hourglass_empty" : (root.editTarget ? "check" : "send")
                iconColor: (input.text.trim() !== "" || root.hasStaged) ? Theme.primary : Theme.surfaceVariantText
                enabled: root.canSend && (input.text.trim() !== "" || root.hasStaged)
                tooltipText: root.editTarget ? I18n.tr("Save the edit") : I18n.tr("Send")
                onClicked: root.send()
            }
        }
    }
}
