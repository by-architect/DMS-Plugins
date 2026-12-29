
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "links.js" as Links
import "markdown.js" as Markdown
import "mentions.js" as Mentions

// Client for the chat manager process, bin/chat-managerd.
//
// Everything real happens in Go: providers are external bridge processes the
// manager supervises, and the message store, media cache and notifications all
// live there (see src/internal/host/protocol.go). This is a view onto that -- it holds
// no message state of its own beyond what is currently on screen, and the
// drafts nobody has sent yet.
//
// Refcounted rather than always-on: state is only streamed while something is
// on screen to show it. The daemon surface sets refCount from whether the
// window or the popout is open.
Item {
    id: root

    // Set by the daemon surface: the link to the manager process, and the
    // plugin's own settings.
    required property var link
    property var pluginData: ({})

    // Stock DMS has no Log singleton -- it is an addition in the forked shell
    // this code came from -- so the plugin carries its own.
    readonly property var log: QtObject {
        function warn(...args) {
            console.warn("chatManager:", args.join(" "));
        }
        function info(...args) {
            console.log("chatManager:", args.join(" "));
        }
    }

    // Providers that have registered themselves, and the settings each supplied.
    //
    // A chat provider is a plugin of its own, so it is switched on by the shell
    // enabling that plugin rather than by a setting kept here. Its daemon
    // registers on load and unregisters on unload. Held in memory and reapplied
    // on reconnect, because the manager starts every provider stopped and has no
    // idea which ones the user has installed.
    property var registeredProviders: ({})

    function registerProvider(providerId, settings) {
        const next = Object.assign({}, root.registeredProviders);
        next[providerId] = settings || ({});
        root.registeredProviders = next;
        root._applyProvider(providerId, true, next[providerId]);
    }

    function unregisterProvider(providerId) {
        const next = Object.assign({}, root.registeredProviders);
        delete next[providerId];
        root.registeredProviders = next;
        root._applyProvider(providerId, false, null);
    }

    function _applyProvider(providerId, enabled, settings) {
        if (!available)
            return;

        root.link.sendRequest("chat.setEnabled", {
            "provider": providerId,
            "enabled": enabled,
            "settings": settings || ({})
        }, response => {
            if (response.error) {
                root.log.warn("could not", enabled ? "start" : "stop", providerId + ":", response.error);
                return;
            }
            root.refresh();
        });
    }

    function _setting(key, fallback) {
        const value = root.pluginData ? root.pluginData[key] : undefined;
        return value !== undefined ? value : fallback;
    }

    property int refCount: 0

    onRefCountChanged: {
        if (refCount > 0)
            ensureSubscription();
        else if (refCount === 0)
            root.link.setSubscribed(false);
    }

    // State is only pushed while something is watching. The shell runs all day
    // with the chat window closed, and a manager narrating every arriving
    // message to a window nobody has open is pure idle cost.
    function ensureSubscription() {
        if (refCount <= 0)
            return;
        if (!root.link.isConnected)
            return;
        root.link.setSubscribed(true);
    }

    // Whether the backend was built with chat support at all. Everything in the
    // UI hangs off this, so an older daemon degrades to hiding the feature
    // rather than erroring on every call.
    readonly property bool available: root.link.isConnected

    // Every discovered chat plugin, running or not.
    property var providers: []

    // Whether the user's enabled providers have been restored this session.
    // Guarded so a later refresh cannot restart a provider the user has since
    // switched off.
    property bool _restoredEnabled: false

    // Conversations across all providers, unread and recency ordered by the
    // backend. Never sorted here -- ordering spans providers, so it has to
    // happen where all of them are visible at once.
    property var chats: []

    // Backfill progress, keyed by provider id, present only while syncing.
    property var syncProgress: ({})

    readonly property bool syncing: Object.keys(syncProgress).length > 0

    // Whether any provider has been enabled. Distinguishes "no plugins
    // installed" from "installed but switched off" in empty states.
    readonly property bool hasEnabledProvider: providers.some(p => p.enabled)

    // Every tag any conversation carries, for the settings toggles.
    property var knownTags: []

    // Conversations after each provider's own hidden-tag setting.
    //
    // Per provider rather than global: which categories exist is a property of
    // the service, so WhatsApp decides about its statuses and channels and a
    // mail plugin decides about its labels. Applied here rather than in each
    // view so the chat list and the runner agree on what is visible.
    readonly property var visibleChats: {
        const out = [];
        for (let i = 0; i < chats.length; i++) {
            if (!isChatHidden(chats[i]))
                out.push(chats[i]);
        }
        return out;
    }

    // isChatHidden reads the hiddenTags list a provider's own settings maintain.
    function isChatHidden(chat) {
        if (!chat)
            return false;

        const hidden = SettingsData.getPluginSetting(chat.provider, "hiddenTags", []);
        if (!hidden || hidden.length === 0)
            return false;

        const tags = chat.tags || [];
        for (let t = 0; t < tags.length; t++) {
            if (hidden.indexOf(tags[t]) !== -1)
                return true;
        }
        return false;
    }

    function refreshTags() {
        if (!available)
            return;
        root.link.sendRequest("chat.tags", null, response => {
            if (!response.error)
                root.knownTags = response.result?.tags || [];
        });
    }

    readonly property int totalUnread: {
        let sum = 0;
        for (let i = 0; i < chats.length; i++) {
            if (!chats[i].archived)
                sum += chats[i].unread || 0;
        }
        return sum;
    }

    // ------------------------------------------------------------ open chat

    // The conversation currently being viewed, as "<provider> <chatId>".
    // A composite key because two providers may legitimately use the same chat
    // id, and a plain string keeps it usable as a model role.
    property string activeProvider: ""
    property string activeChatId: ""

    readonly property bool hasActiveChat: activeProvider !== "" && activeChatId !== ""

    // Messages in the open conversation, oldest first.
    property var messages: []
    property bool loadingHistory: false
    property bool hasMoreHistory: false

    // How many messages the last older page brought, or -1 before any was
    // asked for in this conversation. A provider that fetches history can
    // answer with nothing and still say there is more -- it could not be
    // reached, say -- and a short conversation pages older ones in on its own,
    // so it must not then keep asking in a loop. See canPageOnItsOwn.
    property int _lastOlderCount: -1

    // Whether the view may ask for an older page without the reader scrolling
    // for it: a conversation too short to scroll, with more before it.
    readonly property bool canPageOnItsOwn: hasMoreHistory && !loadingHistory && _lastOlderCount !== 0

    // Where the open conversation had been read when it was opened.
    //
    // A snapshot, deliberately: opening marks the conversation read, so the
    // live value is "now" a moment later and the divider it draws would vanish
    // while the user is still looking at it.
    property real unreadMarkTs: 0

    // The conversation whose opening page is still on its way, as
    // "<provider> <chatId>", and the message to select if a link named one.
    //
    // The page answers with the read position it was fetched at, and marking
    // the conversation read waits for that answer -- so the position is always
    // the one from before this open, however long the page takes and whichever
    // load ends up fetching it.
    property string _openPending: ""
    property string openMessageId: ""
    property int _openSerial: 0

    // The first message the user had not seen when they opened this
    // conversation, or -1. Where the view lands, and where the divider goes.
    readonly property int firstUnreadIndex: {
        if (unreadMarkTs <= 0)
            return -1;
        for (let i = 0; i < messages.length; i++) {
            const msg = messages[i];
            if (msg.fromMe)
                continue;
            if ((msg.ts || 0) > unreadMarkTs)
                return i;
        }
        return -1;
    }

    // No messagesChanged signal is declared: `property var messages` already
    // generates one, and redeclaring it is a duplicate-signal error.
    signal historyLoaded(string provider, string chatId)
    signal sendFailed(string reason)

    // An older page arrived above what was on screen, `count` messages of it.
    // The view uses it to stay on the message the reader was looking at,
    // rather than jumping to the top of what just loaded.
    signal olderLoaded(int count)

    // Opening a conversation, including the one already open. The view places
    // itself on this rather than on activeChatId changing, which says nothing
    // when the same conversation is opened a second time from the launcher.
    signal chatOpened(string provider, string chatId)

    readonly property var activeChat: hasActiveChat ? chatByKey(activeProvider, activeChatId) : null

    function providerById(id) {
        for (let i = 0; i < providers.length; i++) {
            if (providers[i].id === id)
                return providers[i];
        }
        return null;
    }

    // Whether a provider supports a feature. The UI hides affordances rather
    // than offering ones that will fail.
    function supports(providerId, capability) {
        const provider = providerById(providerId);
        if (!provider || !provider.capabilities)
            return false;
        return provider.capabilities.indexOf(capability) !== -1;
    }

    // The same question about the open conversation, which is what nearly every
    // caller inside the window is asking.
    function activeSupports(capability) {
        return root.supports(root.activeProvider, capability);
    }

    // How a provider's message text is formatted, as markdown.js names it: a
    // bridge declares "whatsappMarkup" or "markdown" among its capabilities,
    // and one that declares neither is plain text, shown as it always was.
    function markupOf(providerId) {
        if (root.supports(providerId, "whatsappMarkup"))
            return "whatsapp";
        if (root.supports(providerId, "markdown"))
            return "markdown";
        return "";
    }

    // A message's text without its formatting, on one line -- for the places
    // that have a single line to say what a message is.
    function previewText(text, providerId) {
        return Markdown.plain(text || "", root.markupOf(providerId)).replace(/\s+/g, " ").trim();
    }

    // ------------------------------------------------------------ commands

    function refresh() {
        if (!available)
            return;
        root.link.sendRequest("chat.providers", null, response => {
            if (response.error) {
                root.log.warn("failed to list providers:", response.error);
                return;
            }
            root.providers = response.result?.providers || [];
            if (!root._restoredEnabled) {
                root._restoredEnabled = true;
                root.syncEnabledProviders();
            }
        });
        root.link.sendRequest("chat.chats", null, response => {
            if (response.error) {
                root.log.warn("failed to list chats:", response.error);
                return;
            }
            root.chats = response.result?.chats || [];
        });
        root.refreshTags();
    }

    // Ask the manager even for rooms outside the recent list. Name and
    // partial matches are useful to a person searching, never to a link.
    function resolveLink(provider, address, onDone) {
        if (!available) {
            onDone("");
            return;
        }
        root.link.sendRequest("chat.resolve", {"query": address}, response => {
            const matches = (response.result?.candidates || []).filter(c =>
                c.provider === provider && (c.chatId === address || (c.handles || []).includes(address)));
            onDone(matches.length === 1 ? matches[0].chatId : "");
        });
    }

    // Looking up a link may wait on the provider. Another open, even in
    // the same room, starts immediately and ignores the old reply.
    function _beginOpen(messageId) {
        root._openSerial++;
        root.openMessageId = messageId || "";
        root.loadingHistory = false;
        root._refreshQueued = false;
        root._loadWaiters = [];
    }

    function openChat(provider, chatId, messageId) {
        if (!provider || !chatId)
            return;

        root._beginOpen(messageId);
        // A first guess only, from the cached conversation list: nothing is
        // subscribed while the window is closed, so a conversation opened from
        // the launcher is read out of a list that may be hours old and will
        // happily report nothing waiting. _settleOpen replaces this with the
        // read position the page itself answers with.
        const entry = root.chatByKey(provider, chatId);
        root.unreadMarkTs = !messageId && entry && (entry.unread || 0) > 0 ? (entry.readUpTo || 0) : 0;

        root._openPending = provider + " " + chatId;

        // Whatever we were typing elsewhere is not being typed any more.
        if (provider !== root._typingProvider || chatId !== root._typingChatId)
            root.stopTyping();

        root.activeProvider = provider;
        root.activeChatId = chatId;
        root.messages = [];
        root.hasMoreHistory = false;
        root._lastOlderCount = -1;

        // Tell the backend what is on screen, so a message the user is already
        // looking at does not also raise a notification. Marking it read waits
        // for the page -- see _settleOpen.
        setFocus(provider, chatId);
        loadHistory(0);
        loadMembers(provider, chatId);

        root.chatOpened(provider, chatId);
    }

    // openChatAt opens a conversation positioned around a moment in time,
    // used when jumping to a search result.
    //
    // Loads the page ending just after the target rather than the newest page,
    // so the message the user picked is actually on screen.
    function openChatAt(provider, chatId, ts, messageId) {
        if (!provider || !chatId)
            return;

        root._beginOpen(messageId);
        // Jumping to a search result is a deliberate destination, so no unread
        // mark: the view belongs at the message that was picked, and nothing
        // here waits for a read position it is not going to use.
        root.unreadMarkTs = 0;
        root._openPending = "";

        if (provider !== root._typingProvider || chatId !== root._typingChatId)
            root.stopTyping();

        root.activeProvider = provider;
        root.activeChatId = chatId;
        root.messages = [];
        root.hasMoreHistory = false;
        root._lastOlderCount = -1;

        setFocus(provider, chatId);
        loadHistory(ts > 0 ? ts + 1 : 0);
        loadMembers(provider, chatId);
        markRead();

        root.chatOpened(provider, chatId);
    }

    function closeChat() {
        root._beginOpen("");
        root.stopTyping();
        root.activeProvider = "";
        root.activeChatId = "";
        root.messages = [];
        root.hasMoreHistory = false;
        root.unreadMarkTs = 0;
        root._openPending = "";
        setFocus("", "");
    }

    // chatByKey finds a conversation in the cached list, or null.
    function chatByKey(provider, chatId) {
        for (let i = 0; i < chats.length; i++) {
            const chat = chats[i];
            if (chat.provider === provider && chat.id === chatId)
                return chat;
        }
        return null;
    }

    function setFocus(provider, chatId) {
        if (!available)
            return;
        root.link.sendRequest("chat.setFocus", {
            "provider": provider,
            "chatId": chatId
        }, null);
    }

    // A refresh of the open conversation was asked for while a load was already
    // in flight. It runs as soon as that load is back rather than being
    // dropped: the load in flight may have been asked before the message that
    // prompted the refresh was stored, and nothing else would ever fetch it.
    property bool _refreshQueued: false

    // The most a refresh asks for at once. Everything on screen is refreshed
    // up to this; past it, what is older than the refresh is kept as it was.
    readonly property int maxRefreshPage: 500

    // loadHistory fetches a page ending before the given timestamp. Pass 0 for
    // the newest page. An older page is fifty messages unless pageSize says
    // otherwise, and onDone, when given, runs once the page has been dealt
    // with -- or turned away, because another load was already running.
    //
    // The newest page means one of two things. Opening a conversation, when
    // nothing of it is on screen yet, it is simply the page. Otherwise it is a
    // refresh -- a push said the store changed -- and it is merged into what is
    // on screen rather than replacing it: replacing it with the newest fifty
    // dropped every older page the reader had scrolled back through, cut a long
    // unread run off at its top, and moved the selection onto a different
    // message, all because a message had arrived somewhere.
    function loadHistory(before, pageSize, onDone) {
        if (!available || !hasActiveChat) {
            if (onDone)
                onDone();
            return;
        }
        if (root.loadingHistory) {
            // An older page is the reader's to ask for again by scrolling. A
            // refresh is not, so it waits for the load in flight.
            if (!before)
                root._refreshQueued = true;
            if (onDone)
                onDone();
            return;
        }

        const provider = root.activeProvider;
        const chatId = root.activeChatId;
        const refreshing = !before && root.messages.length > 0;
        root.loadingHistory = true;
        root._refreshQueued = false;

        let limit = before && pageSize > 0 ? pageSize : 50;
        if (refreshing) {
            // Everything already on screen, and room for what has arrived
            // since, so the answer speaks for all of it -- delivery ticks,
            // deletions, a fetched attachment -- and not only for the newest
            // fifty.
            limit = Math.min(root.maxRefreshPage, root.messages.length + 50);
        } else if (!before) {
            // A page big enough to reach the unread mark, with room above it
            // for the conversation it is part of. Paging backwards is the user
            // asking for fifty more.
            const entry = root.chatByKey(provider, chatId);
            const unread = entry ? (entry.unread || 0) : 0;
            if (unread > 0)
                limit = Math.min(500, Math.max(limit, unread + 20));
        }

        const serial = root._openSerial;
        const messageId = !before && root._openPending ? root.openMessageId : "";
        root.link.sendRequest("chat.history", {
            "provider": provider,
            "chatId": chatId,
            "messageId": messageId,
            "before": before || 0,
            "limit": limit
        }, response => {
            if (serial !== root._openSerial)
                return;
            root.loadingHistory = false;

            const page = response.result?.messages || [];
            if (messageId && !page.some(msg => msg.id === messageId))
                ToastService.showError(I18n.tr("The linked message is unavailable"));

            if (response.error) {
                root.log.warn("failed to load history:", response.error);
                // Still an open, as far as the conversation is concerned: it is
                // on screen, so it should not stay unread because its messages
                // could not be fetched.
                root._settleOpen(provider, chatId, before, null);
                root._runQueuedRefresh();
                if (onDone)
                    onDone();
                root._wakeLoadWaiters();
                return;
            }

            // Before the messages, so the mark is in place by the time anything
            // reacts to them: the view reads it to decide where to land.
            root._settleOpen(provider, chatId, before, response.result);

            const pageHasMore = response.result?.hasMore === true;

            if (before) {
                root.hasMoreHistory = pageHasMore;
                root._lastOlderCount = page.length;
                if (page.length > 0) {
                    root.messages = page.concat(root.messages);
                    root.olderLoaded(page.length);
                }
            } else if (refreshing) {
                const merged = root._mergeRefresh(page, pageHasMore);
                root.hasMoreHistory = merged.hasMore;
                // Left alone when nothing changed. Most pushes are about some
                // other conversation, and replacing the list with an identical
                // one still rebuilds every row and puts the view back where it
                // thinks it was.
                if (!root._sameMessages(merged.messages, root.messages))
                    root.messages = merged.messages;
            } else {
                root.hasMoreHistory = pageHasMore;
                root.messages = page;
            }

            root.historyLoaded(provider, chatId);
            root._runQueuedRefresh();
            if (onDone)
                onDone();
            root._wakeLoadWaiters();
        });
    }

    // What is waiting for the load in flight to finish before it asks for a
    // page of its own -- see loadBackTo.
    property var _loadWaiters: []

    function _afterLoad(fn) {
        root._loadWaiters = root._loadWaiters.concat([fn]);
    }

    // _wakeLoadWaiters runs what was waiting, once nothing is loading: a
    // queued refresh may have started another load straight away, and then
    // they wait for that one too.
    function _wakeLoadWaiters() {
        if (root.loadingHistory || root._loadWaiters.length === 0)
            return;
        const waiting = root._loadWaiters;
        root._loadWaiters = [];
        for (let i = 0; i < waiting.length; i++)
            waiting[i]();
    }

    // The most pages loadBackTo reads, and how big each is: five thousand
    // messages back. A search result further back than that is opened on a
    // page of its own instead (see openChatAt), which the window can show but
    // not scroll down from to the newest.
    readonly property int backPageSize: 250
    readonly property int maxBackPages: 20

    // loadBackTo pages older messages into the open conversation until it
    // reaches back to ts, then says whether it got there: onDone(reached).
    //
    // Older pages above what is on screen rather than a page around ts on its
    // own, so the conversation is still one piece from there to the newest
    // message -- a search result jumped to can be read on from, down to now.
    function loadBackTo(ts, onDone) {
        const provider = root.activeProvider;
        const chatId = root.activeChatId;
        let pages = 0;

        const step = () => {
            if (provider !== root.activeProvider || chatId !== root.activeChatId) {
                onDone(false);
                return;
            }
            if (root.messages.length > 0 && (root.messages[0].ts || 0) <= ts) {
                onDone(true);
                return;
            }
            if (root.messages.length === 0 || !root.hasMoreHistory || pages >= root.maxBackPages) {
                onDone(false);
                return;
            }
            if (root.loadingHistory) {
                root._afterLoad(step);
                return;
            }
            pages++;
            const oldest = root.messages[0].id;
            root.loadHistory(root.messages[0].ts, root.backPageSize, () => {
                // Nothing older arrived: asking again would only ask again.
                if (root.messages.length > 0 && root.messages[0].id === oldest && provider === root.activeProvider && chatId === root.activeChatId) {
                    onDone((root.messages[0].ts || 0) <= ts);
                    return;
                }
                step();
            });
        };
        step();
    }

    function _runQueuedRefresh() {
        if (!root._refreshQueued)
            return;
        root._refreshQueued = false;
        root.loadHistory(0);
    }

    // _mergeRefresh is what the open conversation holds once a refresh brought
    // `page`, the newest messages, with `messages` what is on screen now.
    //
    // A refresh never adds anything above the oldest message on screen: that
    // is the reader's position, and growing the list over their head would
    // move what they are reading.
    function _mergeRefresh(page, pageHasMore) {
        const current = root.messages;
        if (current.length === 0 || page.length === 0)
            return {
                "messages": page,
                "hasMore": pageHasMore
            };

        const floor = current[0].ts || 0;
        const pageStart = page[0].ts || 0;

        // The page reaches back past everything on screen, so it speaks for
        // all of it: whatever it lacks there has been deleted.
        if (!pageHasMore || pageStart <= floor) {
            const kept = [];
            for (let i = 0; i < page.length; i++) {
                if ((page[i].ts || 0) >= floor)
                    kept.push(page[i]);
            }
            return {
                "messages": kept,
                "hasMore": pageHasMore || pageStart < floor
            };
        }

        // More is on screen than one refresh fetches. What is older than the
        // page stays as it was, and the page answers for the rest.
        const inPage = {};
        for (let i = 0; i < page.length; i++)
            inPage[page[i].id] = true;
        const older = [];
        for (let i = 0; i < current.length; i++) {
            const msg = current[i];
            if ((msg.ts || 0) < pageStart && !inPage[msg.id])
                older.push(msg);
        }
        return {
            "messages": older.concat(page),
            "hasMore": root.hasMoreHistory
        };
    }

    function _sameMessages(a, b) {
        if (a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i].id !== b[i].id)
                return false;
        }
        return JSON.stringify(a) === JSON.stringify(b);
    }

    // Where each message on screen is, by id.
    //
    // The selection, the place the view is pinned to and a reply's quote all
    // refer to messages by id, because positions move: older pages arrive
    // above, and a refresh can remove a message from the middle.
    readonly property var messageIndex: {
        const out = {};
        for (let i = 0; i < messages.length; i++)
            out[messages[i].id] = i;
        return out;
    }

    function indexOfMessage(id) {
        if (!id)
            return -1;
        const at = root.messageIndex[id];
        return at === undefined ? -1 : at;
    }

    function messageById(id) {
        const at = root.indexOfMessage(id);
        return at < 0 ? null : root.messages[at];
    }

    // _settleOpen finishes opening a conversation once its first page is here.
    //
    // Two things in one place because their order is the whole point: the page
    // reports where the conversation had been read, and only then is it marked
    // read. The other way round -- which is what marking read on open did --
    // the answer describes a conversation that was already caught up, and the
    // view has nowhere to jump to.
    //
    // A manager too old to report a read position leaves the guess made when
    // the conversation was opened, which is what this used to rely on.
    function _settleOpen(provider, chatId, before, result) {
        if (before || root._openPending !== provider + " " + chatId)
            return;
        root._openPending = "";

        const readUpTo = result ? result.readUpTo : undefined;
        if (!root.openMessageId && readUpTo !== undefined)
            root.unreadMarkTs = (result.unread || 0) > 0 ? readUpTo : 0;

        root.markRead();
    }

    // loadOlder pages backwards from the oldest message on screen.
    function loadOlder() {
        if (!hasMoreHistory || root.messages.length === 0)
            return;
        loadHistory(root.messages[0].ts);
    }

    // sendText sends into the open conversation. onDone, if given, hears
    // whether it went: the composer has already cleared what was typed by then,
    // and puts it back when it did not.
    function sendText(text, replyTo, onDone) {
        if (!available || !hasActiveChat)
            return;
        if (!text || text.length === 0)
            return;

        const params = {
            "provider": root.activeProvider,
            "chatId": root.activeChatId,
            "text": root.withMentions(text)
        };
        if (replyTo)
            params.replyTo = replyTo;

        // A message sent is the end of typing it.
        root.stopTyping();

        root.link.sendRequest("chat.send", params, response => {
            if (response.error) {
                root.log.warn("send failed:", response.error);
                root.sendFailed(response.error);
                ToastService.showError(I18n.tr("Message not sent"), response.error);
            }
            // On success the backend has already stored the message and will
            // push new state; refreshing here would race that.
            if (onDone)
                onDone(!response.error);
        });
    }

    // sendFiles sends attachments into the open conversation, the caption and
    // the reply riding on the first of them.
    function sendFiles(paths, caption, replyTo, onDone) {
        if (!available || !hasActiveChat || !paths || paths.length === 0)
            return;

        const params = {
            "provider": root.activeProvider,
            "chatId": root.activeChatId,
            "attachments": paths
        };
        if (caption)
            params.text = root.withMentions(caption);
        if (replyTo)
            params.replyTo = replyTo;

        root.stopTyping();

        root.link.sendRequest("chat.send", params, response => {
            if (response.error) {
                root.log.warn("attachment send failed:", response.error);
                root.sendFailed(response.error);
                ToastService.showError(I18n.tr("Attachment not sent"), response.error);
            }
            if (onDone)
                onDone(!response.error);
        });
    }

    // revoke deletes a message for everyone. Only offered where the provider
    // declared it can, since most services allow it only within a time window.
    function revoke(provider, chatId, messageId) {
        if (!available)
            return;
        root.link.sendRequest("chat.revoke", {
            "provider": provider,
            "chatId": chatId,
            "messageId": messageId
        }, response => {
            if (response.error) {
                root.log.warn("delete failed:", response.error);
                ToastService.showError(I18n.tr("Message not deleted"), response.error);
                return;
            }
            root._updateOpenMessage(provider, chatId, messageId, msg => {
                const tombstone = Object.assign({}, msg);
                tombstone.kind = "deleted";
                tombstone.text = "";
                tombstone.mediaPath = "";
                tombstone.mediaRef = "";
                return tombstone;
            });
        });
    }

    // deleteLocal removes a message from this device only.
    //
    // Always available: it touches only our own store, so it works even where a
    // provider has no notion of deleting for everyone.
    function deleteLocal(provider, chatId, messageId) {
        if (!available)
            return;
        root.link.sendRequest("chat.deleteLocal", {
            "provider": provider,
            "chatId": chatId,
            "messageId": messageId
        }, response => {
            if (response.error) {
                root.log.warn("local delete failed:", response.error);
                ToastService.showError(I18n.tr("Message not deleted"), response.error);
                return;
            }
            root._updateOpenMessage(provider, chatId, messageId, () => null);
        });
    }

    // _updateOpenMessage changes one message of the open conversation in place,
    // or drops it when change returns null.
    //
    // What was deleted goes from the screen at once rather than at the next
    // push, which is only streamed while a window is subscribed -- and which
    // never covered a message paged in from further back than a refresh reaches.
    function _updateOpenMessage(provider, chatId, messageId, change) {
        if (provider !== root.activeProvider || chatId !== root.activeChatId)
            return;
        const at = root.indexOfMessage(messageId);
        if (at < 0)
            return;

        const next = root.messages.slice();
        const updated = change(next[at]);
        if (updated)
            next[at] = updated;
        else
            next.splice(at, 1);
        root.messages = next;
    }

    // ------------------------------------------------------------ drafts

    // What was being written in each conversation and not sent, as
    // "<provider> <chatId>" -> { text, staged }.
    //
    // Kept here rather than in the composer because the window and the popout
    // each have one, and a draft belongs to the conversation, not to whichever
    // of them it was typed in. Memory only: a draft is a moment's work.
    property var _drafts: ({})

    function draftFor(provider, chatId) {
        return root._drafts[provider + " " + chatId] || null;
    }

    function saveDraft(provider, chatId, text, staged) {
        if (!provider || !chatId)
            return;
        const key = provider + " " + chatId;
        const empty = (text || "") === "" && (!staged || staged.length === 0);
        if (empty && !(key in root._drafts))
            return;

        const next = Object.assign({}, root._drafts);
        if (empty)
            delete next[key];
        else
            next[key] = {
                "text": text || "",
                "staged": staged ? staged.slice() : []
            };
        root._drafts = next;
    }

    // ------------------------------------------------------------ emoji

    // The emoji picked most recently, newest first: what the emoji picker
    // opens on, and what the reaction picker offers first. Kept with the
    // plugin's settings, so they are still there after a restart.
    readonly property var recentEmoji: {
        const saved = root._setting("recentEmoji", []);
        return Array.isArray(saved) ? saved : [];
    }

    function noteEmoji(emoji) {
        if (!emoji)
            return;
        const next = [emoji].concat(root.recentEmoji.filter(e => e !== emoji)).slice(0, 24);
        PluginService.savePluginData("chatManager", "recentEmoji", next);
    }

    readonly property LinkPreviews linkPreviews: LinkPreviews {
        link: root.link
        enabled: root._setting("fetchLinkPreviews", true)
    }

    // openLink opens a link out of a message, if it is one worth opening.
    //
    // One door for all of them, because they all come from the same untrusted
    // place: the text somebody sent, or the preview target their message
    // carried. Handing either straight to xdg-open is handing the sender the
    // choice of which program runs on this machine, so only http and https get
    // through -- see links.js.
    function openLink(url) {
        if (!Links.isWebUrl(url)) {
            root.log.warn("not opening a link that is not http(s):", url);
            return;
        }
        Quickshell.execDetached(["xdg-open", url]);
    }

    // copyFileToClipboard puts a file on the clipboard as a file, so it can be
    // pasted into anything that accepts one rather than only as a path.
    function copyFileToClipboard(path) {
        if (!path)
            return;

        // wl-copy reads the bytes and takes the mime type from the file, which
        // is what makes the paste land as an image rather than as text.
        Quickshell.execDetached(["sh", "-c", "wl-copy --type \"$(file -b --mime-type \"$1\")\" < \"$1\"", "sh", path]);
        ToastService.showInfo(I18n.tr("Attachment copied"));
    }

    // sendTo sends into a conversation that is not the open one, and says
    // whether it worked rather than reporting it itself.
    //
    // sendText above is for the conversation on screen and takes its target
    // from the view; this is for everything that picks a destination instead --
    // forwarding, and the launcher sharing the clipboard into a chat.
    function sendTo(targetProvider, targetChatId, text, attachments, callback) {
        const files = attachments || [];
        if (!available || (!text && files.length === 0)) {
            if (callback)
                callback("nothing to send");
            return;
        }

        const params = {
            "provider": targetProvider,
            "chatId": targetChatId
        };
        if (text)
            params.text = text;
        if (files.length > 0)
            params.attachments = files;

        root.link.sendRequest("chat.send", params, response => {
            if (response.error)
                root.log.warn("send failed:", response.error);
            if (callback)
                callback(response.error || "");
        });
    }

    // forward re-sends a message's text into another conversation.
    //
    // Sent as a fresh message rather than a provider-native forward: the
    // contract has no forward verb, and every provider can send text.
    function forward(targetProvider, targetChatId, text) {
        if (!available || !text)
            return;
        root.sendTo(targetProvider, targetChatId, text, [], error => {
            if (error) {
                ToastService.showError(I18n.tr("Message not forwarded"), error);
                return;
            }
            ToastService.showInfo(I18n.tr("Message forwarded"));
        });
    }

    function markRead() {
        if (!available || !hasActiveChat)
            return;
        root.link.sendRequest("chat.markRead", {
            "provider": root.activeProvider,
            "chatId": root.activeChatId,
            "upTo": Date.now()
        }, null);
    }

    // fetchMedia downloads a deferred attachment and hands back its path.
    //
    // Media is not downloaded during history sync, so opening an image is what
    // actually fetches it -- see the mediaRef contract in docs/CHAT-PLUGINS.md.
    function fetchMedia(provider, chatId, messageId, callback) {
        if (!available)
            return;

        root.link.sendRequest("chat.fetchMedia", {
            "provider": provider,
            "chatId": chatId,
            "messageId": messageId
        }, response => {
            if (response.error) {
                root.log.warn("media fetch failed:", response.error);
                ToastService.showError(I18n.tr("Could not load attachment"), response.error);
                if (callback)
                    callback("");
                return;
            }
            if (callback)
                callback(response.result?.path || "");
        });
    }

    function search(query, callback) {
        if (!available || !query) {
            if (callback)
                callback([], []);
            return;
        }

        root.link.sendRequest("chat.search", {
            "query": query,
            "limit": 50
        }, response => {
            if (response.error) {
                root.log.warn("search failed:", response.error);
                if (callback)
                    callback([], []);
                return;
            }
            if (callback)
                callback(response.result?.messages || [], response.result?.chats || []);
        });
    }

    // searchChat finds messages in one conversation, newest first: the search
    // bar inside an open conversation (Ctrl+Shift+F). Everything this device
    // has kept of it, not only what is loaded.
    function searchChat(provider, chatId, query, callback) {
        if (!available || !query || !provider || !chatId) {
            callback([]);
            return;
        }
        root.link.sendRequest("chat.search", {
            "query": query,
            "provider": provider,
            "chatId": chatId,
            "limit": 200
        }, response => {
            if (response.error) {
                root.log.warn("search in conversation failed:", response.error);
                callback([]);
                return;
            }
            // A manager from before a search could be kept to one
            // conversation answers for all of them; the rest are not this one.
            const hits = (response.result?.messages || []).filter(h => h.provider === provider && h.chatId === chatId);
            callback(hits);
        });
    }

    // ------------------------------------------------------------ mentions

    // Who is in each conversation, as its provider listed them, by
    // "<provider> <chatId>" -- see loadMembers. Kept while the shell runs: a
    // list asked for again replaces it.
    property var _members: ({})

    function membersFor(provider, chatId) {
        return root._members[provider + " " + chatId] || [];
    }

    // loadMembers asks a provider with the members capability who is in a
    // conversation, for the composer's "@" picker. Asked when a conversation
    // opens and again when a mention is started, so the list is there before
    // it is wanted and current when it is.
    function loadMembers(provider, chatId) {
        if (!available || !provider || !chatId || !root.supports(provider, "members"))
            return;
        root.link.sendRequest("chat.members", {
            "provider": provider,
            "chatId": chatId
        }, response => {
            if (response.error) {
                root.log.warn("could not list who is in the conversation:", response.error);
                return;
            }
            const next = Object.assign({}, root._members);
            next[provider + " " + chatId] = response.result?.members || [];
            root._members = next;
        });
    }

    // mentionPool is everyone who can be mentioned in the open conversation:
    // its members, then whoever has written in what is loaded (mentions.js).
    function mentionPool() {
        return Mentions.pool(root.membersFor(root.activeProvider, root.activeChatId), root.messages);
    }

    // withMentions is text with each "@Name" picked from the members turned
    // into the mention its provider writes -- for Matrix, a pill that notifies.
    // Text without any, or for a provider without the markup, is unchanged.
    function withMentions(text) {
        return Mentions.link(text, root.membersFor(root.activeProvider, root.activeChatId));
    }

    function setArchived(provider, chatId, archived) {
        if (!available)
            return;
        root.link.sendRequest("chat.setArchived", {
            "provider": provider,
            "chatId": chatId,
            "value": archived
        }, null);
    }

    function setMuted(provider, chatId, muted) {
        if (!available)
            return;
        root.link.sendRequest("chat.setMuted", {
            "provider": provider,
            "chatId": chatId,
            "value": muted
        }, null);
    }

    // ------------------------------------------------------------ unread

    // Where the unread cycle has got to, as "<provider> <chatId>". Kept so a
    // keybind pressed repeatedly walks the list instead of reopening whichever
    // conversation happens to be newest.
    property string _unreadCursor: ""

    // Conversations with something waiting, oldest activity first.
    //
    // Oldest first on purpose: working through a backlog means starting at the
    // one that has been waiting longest, and it makes the cycle order stable
    // while new messages arrive at the other end.
    readonly property var unreadChats: {
        const out = [];
        for (let i = 0; i < chats.length; i++) {
            const chat = chats[i];
            if ((chat.unread || 0) <= 0 || chat.archived)
                continue;
            if (isChatHidden(chat))
                continue;
            out.push(chat);
        }
        out.sort((a, b) => (a.lastTs || 0) - (b.lastTs || 0));
        return out;
    }

    readonly property int unreadChatCount: unreadChats.length

    // nextUnread picks the conversation after the last one this cycle opened,
    // wrapping at the end. Returns null when nothing is waiting.
    function nextUnread() {
        const waiting = root.unreadChats;
        if (waiting.length === 0)
            return null;

        let at = -1;
        for (let i = 0; i < waiting.length; i++) {
            if (root._unreadCursor === waiting[i].provider + " " + waiting[i].id) {
                at = i;
                break;
            }
        }

        const chat = waiting[(at + 1) % waiting.length];
        root._unreadCursor = chat.provider + " " + chat.id;
        return chat;
    }

    // cycleUnread hands the next unread conversation to its callback, after
    // refreshing what is known.
    //
    // Refreshed rather than trusted: the keybind works with the window closed,
    // and with nothing on screen the state stream is not subscribed, so what is
    // held here may be minutes old. Opening is the caller's business -- the
    // window and the launcher open a conversation in different ways.
    function cycleUnread(onPicked) {
        if (!available) {
            if (onPicked)
                onPicked(null);
            return;
        }

        root.link.sendRequest("chat.unread", null, response => {
            if (response.error) {
                root.log.warn("failed to list unread conversations:", response.error);
                if (onPicked)
                    onPicked(null);
                return;
            }

            const waiting = response.result?.chats || [];
            // Fold what came back into the cached list so the ordering and the
            // hidden-tag filtering above apply to fresh data.
            root.chats = root._mergeChats(waiting);

            if (onPicked)
                onPicked(root.nextUnread());
        });
    }

    // _mergeChats overlays a fresh set onto what is cached, so a partial answer
    // never makes conversations it did not mention disappear.
    function _mergeChats(fresh) {
        const byKey = {};
        for (let i = 0; i < fresh.length; i++)
            byKey[fresh[i].provider + " " + fresh[i].id] = fresh[i];

        const merged = [];
        for (let i = 0; i < root.chats.length; i++) {
            const chat = root.chats[i];
            const key = chat.provider + " " + chat.id;
            if (byKey[key]) {
                merged.push(byKey[key]);
                delete byKey[key];
            } else if ((chat.unread || 0) > 0) {
                // It was unread and the fresh answer does not list it, so it
                // has since been read.
                const copy = Object.assign({}, chat);
                copy.unread = 0;
                merged.push(copy);
            } else {
                merged.push(chat);
            }
        }
        for (const key in byKey)
            merged.push(byKey[key]);

        return merged;
    }

    // ------------------------------------------------------------ reactions

    // react puts a reaction on a message in the open conversation, or takes
    // ours back when it is already there: the same press both ways, the way a
    // reaction under a message works everywhere else.
    function react(messageId, key) {
        if (!available || !hasActiveChat || !messageId || !key || !root.activeSupports("reactions"))
            return;

        const provider = root.activeProvider;
        const chatId = root.activeChatId;
        const msg = root.messageById(messageId);
        const existing = msg ? (msg.reactions || []).find(r => r.key === key) : null;
        const remove = existing ? existing.mine === true : false;

        // On screen at once. The push that follows says what really happened,
        // and a failure puts it back the way it was.
        root._updateOpenMessage(provider, chatId, messageId, m => root._withReaction(m, key, !remove));

        root.link.sendRequest(remove ? "chat.unreact" : "chat.react", {
            "provider": provider,
            "chatId": chatId,
            "messageId": messageId,
            "key": key
        }, response => {
            if (!response.error)
                return;
            root.log.warn("reaction failed:", response.error);
            ToastService.showError(remove ? I18n.tr("Reaction not removed") : I18n.tr("Reaction not sent"), response.error);
            root._updateOpenMessage(provider, chatId, messageId, m => root._withReaction(m, key, remove));
        });
    }

    // _withReaction is a message with our reaction under one key added, or
    // taken away.
    function _withReaction(msg, key, mine) {
        const copy = Object.assign({}, msg);
        const reactions = (msg.reactions || []).map(r => Object.assign({}, r));
        const at = reactions.findIndex(r => r.key === key);

        if (mine) {
            if (at < 0)
                reactions.push({
                    "key": key,
                    "count": 1,
                    "mine": true,
                    "senders": []
                });
            else if (!reactions[at].mine) {
                reactions[at].count += 1;
                reactions[at].mine = true;
            }
        } else if (at >= 0 && reactions[at].mine) {
            reactions[at].count -= 1;
            reactions[at].mine = false;
            if (reactions[at].count <= 0)
                reactions.splice(at, 1);
        }

        copy.reactions = reactions;
        return copy;
    }

    // ------------------------------------------------------------ editing

    // canEdit is whether a message is one of ours that its provider lets us
    // edit: text only, and only once it has actually been sent.
    function canEdit(msg) {
        if (!msg || !msg.fromMe || msg.kind !== "text")
            return false;
        if (msg.status === "pending" || msg.status === "failed")
            return false;
        return root.supports(msg.provider || root.activeProvider, "edit");
    }

    // lastEditable is our newest message in the open conversation that can be
    // edited, or null -- what Up in an empty message box goes back to.
    function lastEditable() {
        for (let i = root.messages.length - 1; i >= 0; i--) {
            if (root.canEdit(root.messages[i]))
                return root.messages[i];
        }
        return null;
    }

    // editMessage replaces the text of one of our messages in the open
    // conversation. onDone hears whether it went.
    function editMessage(messageId, text, onDone) {
        if (!available || !hasActiveChat || !messageId) {
            if (onDone)
                onDone(false);
            return;
        }

        const provider = root.activeProvider;
        const chatId = root.activeChatId;
        root.link.sendRequest("chat.edit", {
            "provider": provider,
            "chatId": chatId,
            "messageId": messageId,
            "text": root.withMentions(text)
        }, response => {
            if (response.error) {
                root.log.warn("edit failed:", response.error);
                ToastService.showError(I18n.tr("Message not edited"), response.error);
            } else {
                root._updateOpenMessage(provider, chatId, messageId, m => {
                    const copy = Object.assign({}, m);
                    copy.text = text;
                    copy.editedTs = Date.now();
                    return copy;
                });
            }
            if (onDone)
                onDone(!response.error);
        });
    }

    // ------------------------------------------------------------ typing

    // Who is typing where, as "<provider> <chatId>" -> { users, at }. Kept
    // only while it is likely still true: a provider that stops saying so --
    // a bridge restarting mid-sentence -- would otherwise leave somebody
    // typing for ever.
    property var _typing: ({})

    readonly property int typingTimeoutMs: 30000

    function typingFor(provider, chatId) {
        const entry = root._typing[provider + " " + chatId];
        if (!entry || Date.now() - entry.at > root.typingTimeoutMs)
            return [];
        return entry.users;
    }

    // Who is typing in the open conversation, by name.
    readonly property var activeTyping: root.hasActiveChat ? root.typingFor(root.activeProvider, root.activeChatId) : []

    function _onTyping(provider, chatId, users) {
        const key = provider + " " + chatId;
        const next = Object.assign({}, root._typing);
        if (!users || users.length === 0)
            delete next[key];
        else
            next[key] = {
                "users": users,
                "at": Date.now()
            };
        root._typing = next;
    }

    Timer {
        id: typingExpiry

        interval: 5000
        repeat: true
        running: Object.keys(root._typing).length > 0
        onTriggered: {
            const now = Date.now();
            const next = {};
            let changed = false;
            for (const key in root._typing) {
                if (now - root._typing[key].at > root.typingTimeoutMs)
                    changed = true;
                else
                    next[key] = root._typing[key];
            }
            if (changed)
                root._typing = next;
        }
    }

    // The conversation we last told we were typing in, and when.
    property string _typingProvider: ""
    property string _typingChatId: ""
    property real _typingSentAt: 0

    // noteTyping is the composer saying what is in it now.
    //
    // Typing is said at most every few seconds while it goes on, and stopping
    // is said once: when the field empties, the message goes, the conversation
    // changes, or the typing pauses for long enough.
    function noteTyping(text) {
        if (!available || !hasActiveChat || !root.activeSupports("typing"))
            return;
        if ((text || "").trim() === "") {
            root.stopTyping();
            return;
        }

        const same = root._typingProvider === root.activeProvider && root._typingChatId === root.activeChatId;
        if (!same)
            root.stopTyping();
        typingIdle.restart();
        if (same && Date.now() - root._typingSentAt < 4000)
            return;

        root._typingProvider = root.activeProvider;
        root._typingChatId = root.activeChatId;
        root._typingSentAt = Date.now();
        root._sendTyping(root._typingProvider, root._typingChatId, true);
    }

    function stopTyping() {
        typingIdle.stop();
        if (root._typingChatId === "")
            return;

        const provider = root._typingProvider;
        const chatId = root._typingChatId;
        root._typingProvider = "";
        root._typingChatId = "";
        root._typingSentAt = 0;
        root._sendTyping(provider, chatId, false);
    }

    function _sendTyping(provider, chatId, typing) {
        if (!available)
            return;
        root.link.sendRequest("chat.typing", {
            "provider": provider,
            "chatId": chatId,
            "typing": typing
        }, null);
    }

    // A pause in typing, with nothing sent or cleared: said after a while, as
    // other clients do, rather than leaving the other side watching dots.
    Timer {
        id: typingIdle

        interval: 6000
        onTriggered: root.stopTyping()
    }

    // ------------------------------------------------------------ starting

    // Providers that can open a conversation from an address -- @someone,
    // #a-room -- and are connected to do it.
    readonly property var startChatProviders: root.providers.filter(p => p.enabled && p.state === "connected" && (p.capabilities || []).indexOf("startChat") !== -1)

    // startChat opens a conversation from what the user typed to reach it.
    // onDone hears its id, or why there is none.
    function startChat(providerId, handle, onDone) {
        if (!available) {
            if (onDone)
                onDone("", I18n.tr("The chat manager is not running"));
            return;
        }
        root.link.sendRequest("chat.startChat", {
            "provider": providerId,
            "handle": handle
        }, response => {
            if (response.error) {
                root.log.warn("could not start a conversation:", response.error);
                ToastService.showError(I18n.tr("Could not start the conversation"), response.error);
                if (onDone)
                    onDone("", response.error);
                return;
            }
            if (onDone)
                onDone(response.result?.chatId ?? "", "");
        });
    }

    // ------------------------------------------------------------ invites

    // isInvite reports a conversation the user has been asked into and has not
    // answered yet. Providers say so with the "invite" tag -- the shell knows
    // nothing about what being invited means on any one service.
    function isInvite(chat) {
        if (!chat)
            return false;
        return (chat.tags || []).indexOf("invite") !== -1;
    }

    // answerInvite joins the conversation or turns it down.
    //
    // Declining removes it: the conversation stops existing at the provider, so
    // there is nothing left to look at and the open view has to close with it.
    function answerInvite(provider, chatId, accept) {
        if (!available)
            return;

        root.link.sendRequest(accept ? "chat.acceptInvite" : "chat.declineInvite", {
            "provider": provider,
            "chatId": chatId
        }, response => {
            if (response.error) {
                root.log.warn("invite response failed:", response.error);
                ToastService.showError(accept ? I18n.tr("Could not join") : I18n.tr("Could not decline"), response.error);
                return;
            }

            if (accept) {
                ToastService.showInfo(I18n.tr("Joined"));
                return;
            }

            ToastService.showInfo(I18n.tr("Invitation declined"));
            if (root.activeProvider === provider && root.activeChatId === chatId)
                root.closeChat();
        });
    }

    // ------------------------------------------------------------ providers

    function setProviderEnabled(providerId, enabled) {
        if (!available)
            return;

        if (enabled)
            root.registerProvider(providerId, root.registeredProviders[providerId] || ({}));
        else
            root.unregisterProvider(providerId);
    }

    // syncEnabledProviders restarts the bridges of every registered provider.
    //
    // The manager deliberately starts every provider stopped: it has no opinion
    // about which the user wants. Without this, a provider would never come back
    // after the manager restarts.
    function syncEnabledProviders() {
        if (!available)
            return;

        for (const providerId in root.registeredProviders)
            root._applyProvider(providerId, true, root.registeredProviders[providerId]);
    }

    // setProviderNotifications overrides the notification policy for one
    // provider. Only the named keys change; the backend keeps the rest.
    //
    // Held by the backend rather than in settings.json because the backend is
    // what actually decides whether to notify, and a copy in the shell would be
    // one more thing to keep in step.
    function setProviderNotifications(providerId, params) {
        if (!available)
            return;

        const request = {
            "provider": providerId
        };
        for (const key in params)
            request[key] = params[key];

        root.link.sendRequest("chat.setProviderConfig", request, response => {
            if (response.error) {
                root.log.warn("failed to set notification policy:", response.error);
                return;
            }
            root.refresh();
        });
    }

    // pushProviderSettings sends a provider's settings down to its bridge.
    //
    // Settings travel over the socket rather than the bridge reading the
    // shell's config file, which is what lets a bridge be developed and tested
    // entirely outside DMS.
    function pushProviderSettings(providerId) {
        if (!available)
            return;
        root.link.sendRequest("chat.setProviderSettings", {
            "provider": providerId,
            "settings": SettingsData.getPluginSettingsForPlugin(providerId)
        }, null);
    }

    function login(providerId) {
        if (!available)
            return;
        root.link.sendRequest("chat.login", {
            "provider": providerId
        }, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Sign-in failed"), response.error);
            }
        });
    }

    // authSubmit hands typed sign-in details to a provider that asked for them.
    //
    // The values are passed straight through to the bridge and never stored:
    // not here, not in the backend, and not in plugin settings. A password
    // exists only for the duration of this call.
    function authSubmit(providerId, values, onDone) {
        if (!available)
            return;
        root.link.sendRequest("chat.authSubmit", {
            "provider": providerId,
            "values": values
        }, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Sign-in failed"), response.error);
            }
            if (onDone)
                onDone(!response.error, response.error || "");
        });
    }

    function logout(providerId) {
        if (!available)
            return;
        root.link.sendRequest("chat.logout", {
            "provider": providerId
        }, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Sign-out failed"), response.error);
            }
        });
    }

    // purge forgets everything stored for a provider. Destructive, so callers
    // are expected to confirm first.
    function purge(providerId) {
        if (!available)
            return;
        root.link.sendRequest("chat.purge", {
            "provider": providerId
        }, response => {
            if (response.error) {
                ToastService.showError(I18n.tr("Could not clear history"), response.error);
                return;
            }
            root.refresh();
        });
    }

    // refreshProviders re-reads the providers alone -- for a settings page,
    // which is open while nothing streams state to it, and needs to know who
    // is signed in without the whole conversation list coming along.
    function refreshProviders() {
        if (!available)
            return;
        root.link.sendRequest("chat.providers", null, response => {
            if (!response.error)
                root.providers = response.result?.providers || [];
        });
    }

    function rescan() {
        if (!available)
            return;
        root.link.sendRequest("chat.rescan", null, response => {
            if (!response.error)
                root.providers = response.result?.providers || [];
        });
    }

    // pushConfig sends the user's chat preferences to the backend, which owns
    // the notification policy.
    function pushConfig() {
        if (!available)
            return;
        root.link.sendRequest("chat.setConfig", {
            "notificationsEnabled": root._setting("notificationsEnabled", true),
            "notificationPreview": root._setting("notificationPreview", true),
            "notifyGroups": root._setting("notifyGroups", true),
            "notifyArchived": root._setting("notifyArchived", false),
            "historyRetentionDays": root._setting("historyRetentionDays", 0),
            "mediaCacheMaxBytes": root._setting("mediaCacheMaxMB", 512) * 1024 * 1024
        }, null);
    }

    // ------------------------------------------------------------ wiring

    // The manager owns the notification policy, so a preference change has to
    // be pushed to it. Settings live in this plugin now, so the whole object is
    // replaced on any change rather than arriving as one signal per field.
    //
    // Debounced because dragging a slider would otherwise send a request per
    // pixel.
    onPluginDataChanged: configDebounce.restart()

    Timer {
        id: configDebounce
        interval: 250
        onTriggered: root.pushConfig()
    }

    Connections {
        target: root.link

        function onChatStateUpdate(data) {
            if (!data)
                return;

            root.providers = data.providers || [];
            root.chats = data.chats || [];
            root.syncProgress = data.sync || ({});

            // A push means the store changed. Refresh the open conversation so
            // a new message appears without the UI polling for it -- queued
            // behind a load already in flight rather than dropped.
            if (root.hasActiveChat)
                root.loadHistory(0);
        }

        function onTypingUpdate(provider, chatId, users) {
            root._onTyping(provider, chatId, users);
        }

        function onIsConnectedChanged() {
            if (!root.link.isConnected) {
                root.providers = [];
                root.chats = [];
                root.syncProgress = ({});
                root._typing = ({});
                // A manager that comes back is a new one, with every provider
                // stopped again. Without this the next connection skipped
                // restoring them -- it had been done once already -- and chat
                // stayed dead after any manager restart until the shell itself
                // was restarted.
                root._restoredEnabled = false;
                return;
            }

            // The manager starts every provider stopped and knows nothing about
            // the user's preferences, so a fresh connection has to be told both.
            root.ensureSubscription();
            root.pushConfig();
            root.refresh();
        }
    }
}
