pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

// The chat system's headless core.
//
// This used to be three things in the shell itself: a ChatService singleton, a
// Chats section in Settings, and a modal wired into DMSShell. None of that
// exists in stock DMS, so all of it lives here instead -- the shell needs no
// chat code at all to run this.
//
// The IpcHandler below is what replaces the shell's built-in "chats" target, so
// a compositor keybind bound to `dms ipc call chats toggle` keeps working.
PluginComponent {
    id: root

    property var popoutService: null

    readonly property alias chat: chatCore

    PluginGlobalVar {
        id: openVar

        varName: "open"
        defaultValue: false
    }

    ChatLink {
        id: link

        pluginDir: Qt.resolvedUrl(".")
    }

    ChatCore {
        id: chatCore

        link: link
        pluginData: root.pluginData

        // The reference count tells the manager someone is watching, and is
        // nothing but whether something is on screen. With both closed the
        // stream stops, so an arriving message no longer wakes the UI all day
        // for a window nobody has open.
        //
        // Worked out here, from the two surfaces themselves, rather than
        // counted up and down by their contents: the window's content is kept
        // loaded, so it counted itself in at startup and kept the stream
        // running before anything had been opened, and the two counting into
        // one number could leave the popout open with nothing streamed to it.
        refCount: (window.shouldBeVisible ? 1 : 0) + (popout.shouldBeVisible ? 1 : 0)
    }

    // DankModal builds its own layer surface and only loads its content when
    // shown, so it is declared here rather than wrapped in a loader.
    ChatWindow {
        id: window

        chatCore: chatCore
    }

    // The single-conversation popout. The launcher opens this rather than the
    // full window: picking one row there means "read this conversation", and
    // the sidebar would just be the list you came from.
    ChatPopout {
        id: popout

        chatCore: chatCore
    }

    // Called by each chat provider's own daemon. A provider is a separate
    // plugin so it can be installed later without touching this one; enabling
    // that plugin is what switches the provider on, and its settings stay in its
    // own settings page rather than being centralised here.
    function registerProvider(providerId, settings) {
        chatCore.registerProvider(providerId, settings);
    }

    function unregisterProvider(providerId) {
        chatCore.unregisterProvider(providerId);
    }

    // Reached by other plugins through
    // pluginService.pluginDaemonInstances["chatManager"]. The shell used to
    // offer this on PopoutService; stock DMS has no such function, and a plugin
    // cannot add one to a shell singleton.
    //
    // returnQuery is the launcher query Chat Runner opened it from ("c ada"),
    // which Tab goes back to; anything else opening it leaves it out.
    function openChatPopout(provider, chatId, returnQuery, messageId) {
        popout.returnQuery = returnQuery || "";
        popout.openResolved(provider, chatId, messageId);
    }

    // A link from another plugin can name an existing conversation by id
    // or handle. Never start a conversation or join a room from a link.
    function openChatLink(provider, address, messageId, fallback) {
        chatCore.resolveLink(provider, address, chatId => {
            if (chatId)
                root.openChatPopout(provider, chatId, "", messageId);
            else
                fallback();
        });
    }

    function openChatQuery(query) {
        popout.returnQuery = "";
        popout.openQuery(query);
    }

    // Tab in the popout: back to Chat Runner, on the list the conversation was
    // picked from, to pick the next one -- or its whole list when something
    // else opened the popout. Without Chat Runner, the window, whose list is
    // the other place a conversation is picked.
    function backToRunner() {
        const trigger = root.pluginService && typeof root.pluginService.getPluginTrigger === "function" ? root.pluginService.getPluginTrigger("chatRunner") : null;
        const query = popout.returnQuery;
        popout.hidePopout();
        if (trigger === null || trigger === undefined) {
            openVar.set(true);
            return;
        }
        reopenRunner.query = query !== "" ? query : trigger;
        reopenRunner.restart();
    }

    // The launcher opens once the popout has let go of the keyboard: asked in
    // the same moment, the two would fight over it.
    Timer {
        id: reopenRunner

        property string query: ""

        interval: 120
        onTriggered: {
            if (typeof PopoutService !== "undefined" && typeof PopoutService.openDankLauncherV2WithQuery === "function") {
                PopoutService.openDankLauncherV2WithQuery(reopenRunner.query);
                return;
            }
            // Proc.dmsBin: the shell's children do not always have dms on
            // PATH.
            Quickshell.execDetached([Proc.dmsBin, "ipc", "call", "spotlight", "openQuery", reopenRunner.query]);
        }
    }

    Connections {
        target: popout

        function onBackRequested() {
            root.backToRunner();
        }
    }

    // The window and the global var track each other: the var is what the bar
    // widget or another plugin would toggle, and the window also closes itself
    // on Escape or a click outside.
    Connections {
        target: openVar

        function onValueChanged() {
            if (openVar.value)
                window.show();
            else
                window.hide();
        }
    }

    Connections {
        target: window

        function onShouldBeVisibleChanged() {
            openVar.set(window.shouldBeVisible);
        }
    }

    // A notification was clicked. One about a conversation opens it on its
    // own, the way the launcher does; one about several opens the window.
    Connections {
        target: link

        function onOpenRequested(provider, chatId) {
            if (provider !== "" && chatId !== "")
                root.openChatPopout(provider, chatId);
            else
                openVar.set(true);
        }
    }

    IpcHandler {
        target: "chats"

        function toggle(): string {
            openVar.set(!openVar.value);
            return openVar.value ? "CHATS_OPEN_SUCCESS" : "CHATS_CLOSE_SUCCESS";
        }

        function open(): string {
            openVar.set(true);
            return "CHATS_OPEN_SUCCESS";
        }

        function close(): string {
            openVar.set(false);
            return "CHATS_CLOSE_SUCCESS";
        }

        function conversation(provider: string, chatId: string): string {
            if (!chatCore.available)
                return "CHATS_UNAVAILABLE: the chat manager is not running";

            root.openChatPopout(provider, chatId);
            return "CHATS_OPEN_SUCCESS";
        }

        // One conversation on its own, by whatever the caller has for it: a
        // name, a number in any formatting, an address, or provider:chatId.
        // More than one match asks which, in the popout itself, rather than
        // guessing who a keybind meant to write to.
        function popout(query: string): string {
            if (!chatCore.available)
                return "CHATS_UNAVAILABLE: the chat manager is not running";

            root.openChatQuery(query);
            return "CHATS_OPEN_SUCCESS";
        }

        // A conversation opened from an address, where the provider can: a
        // person you have no conversation with yet, a room to join. The
        // existing conversation, when there is one.
        //
        // Answered before it is open, since opening means asking the provider;
        // if it refuses, a toast says why.
        function start(provider: string, handle: string): string {
            if (!chatCore.available)
                return "CHATS_UNAVAILABLE: the chat manager is not running";
            if (!chatCore.supports(provider, "startChat"))
                return `CHATS_UNSUPPORTED: ${provider} cannot start conversations`;

            chatCore.startChat(provider, handle, chatId => {
                if (chatId !== "")
                    root.openChatPopout(provider, chatId);
            });
            return "CHATS_START_PENDING";
        }

        // Step through the conversations with something waiting, one per
        // press: the keybind equivalent of working down the unread list.
        //
        // The answer comes back before the conversation is on screen, because
        // finding out what is unread means asking the manager. Bound to a key,
        // that reads as instant.
        function unread(): string {
            if (!chatCore.available)
                return "CHATS_UNAVAILABLE: the chat manager is not running";

            chatCore.cycleUnread(chat => {
                if (chat)
                    root.openChatPopout(chat.provider, chat.id);
            });
            return "CHATS_UNREAD_CYCLE";
        }

        // What is waiting, without opening anything.
        //
        // As of the last update: with the window closed nothing is subscribed
        // to the manager's state, so this is what was last known rather than a
        // fresh count. Calling unread() above refreshes it as a side effect.
        function unreadStatus(): string {
            if (!chatCore.available)
                return "CHATS_UNAVAILABLE: the chat manager is not running";

            return `CHATS_UNREAD: chats=${chatCore.unreadChatCount} messages=${chatCore.totalUnread}`;
        }

        function status(): string {
            if (!chatCore.available)
                return "CHATS_UNAVAILABLE: the chat manager is not running";

            const enabled = chatCore.providers.filter(p => p.enabled).length;
            return `CHATS_STATUS: open=${openVar.value} providers=${chatCore.providers.length} enabled=${enabled} chats=${chatCore.chats.length}`;
        }
    }
}
