pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modals.Common
import qs.Services
import qs.Widgets

// A single conversation, on its own.
//
// Distinct from the full chat window: no conversation list, no navigation --
// just one thread, opened by name, number or id. It exists for the quick reply,
// where opening the whole window and hunting for a person is more work than the
// reply itself.
//
// When a query matches more than one conversation it asks rather than guessing,
// because opening the wrong chat means sending a message to the wrong person.
DankModal {
    id: chatPopout

    // The chat core, handed down from the plugin daemon. It was a shell
    // singleton before this became a plugin, which is why it used to be
    // reachable from anywhere without being passed.
    //
    // Deliberately not called "chat": several of these components already use
    // that name for the conversation being shown, which is a different thing.
    required property var chatCore

    layerNamespace: "dms:chat-popout"

    modalWidth: 920
    modalHeight: 840
    backgroundColor: Theme.withAlpha(Theme.surfaceContainer, Theme.popupTransparency)
    cornerRadius: Theme.cornerRadius
    visible: false

    // While the conversation has an overlay up -- help, a delete confirmation,
    // a forward picker -- Escape belongs to that overlay. Without this the
    // whole window closes on the first press and the overlay never sees it.
    // An edit in progress holds it too: Escape leaves the edit, and only then
    // closes the window.
    closeOnEscapeKey: !(contentLoader.item?.holdsEscape ?? false)

    // The launcher query this was opened from, when Chat Runner opened it
    // ("c ada"), for Tab to go back to; "" when something else did.
    property string returnQuery: ""

    // Tab: back to where the conversation was picked. The daemon knows where
    // that is -- see backToRunner there.
    signal backRequested

    // Candidates when a query was ambiguous. Empty once one is chosen.
    property var candidates: []
    property string pendingQuery: ""
    property bool resolving: false
    property string resolveError: ""

    // open resolves whatever identifier the caller has and shows the result.
    //
    // Accepts "provider:chatId", a raw chat id, a phone number in any
    // formatting, or a name. Which of those a provider actually supports is the
    // backend's problem, not the caller's.
    function openQuery(query) {
        chatPopout.candidates = [];
        chatPopout.resolveError = "";
        chatPopout.pendingQuery = query || "";

        if (!query) {
            showPopout();
            return;
        }

        chatPopout.resolving = true;
        chatPopout.chatCore.link.sendRequest("chat.resolve", {
            "query": query,
            "limit": 10
        }, response => {
            chatPopout.resolving = false;

            if (response.error) {
                chatPopout.resolveError = response.error;
                chatPopout.showPopout();
                return;
            }

            const found = response.result?.candidates || [];
            if (found.length === 0) {
                chatPopout.resolveError = I18n.tr("No conversation matches %1").arg(query);
                chatPopout.showPopout();
                return;
            }

            if (found.length === 1) {
                chatPopout.openResolved(found[0].provider, found[0].chatId);
                return;
            }

            // More than one match: let the user say which.
            chatPopout.candidates = found;
            chatPopout.showPopout();
        });
    }

    function openResolved(provider, chatId, messageId) {
        chatPopout.candidates = [];
        chatPopout.resolveError = "";
        showPopout();
        Qt.callLater(() => chatPopout.chatCore.openChat(provider, chatId, messageId));
    }

    function showPopout() {
        chatPopout.open();
        chatPopout.shouldHaveFocus = true;
        Qt.callLater(() => chatPopout.contentLoader.item?.takeFocus());
    }

    function hidePopout() {
        chatPopout.chatCore.setFocus("", "");
        Qt.callLater(() => chatPopout.close());
    }

    onDialogClosed: {
        chatPopout.chatCore.setFocus("", "");
        chatPopout.candidates = [];
    }

    content: Component {
        ChatPopoutContent {
            chatCore: chatPopout.chatCore
            popout: chatPopout
            onScreen: chatPopout.shouldBeVisible
            onCloseRequested: chatPopout.hidePopout()
        }
    }
}
