# Notification Panel

A fullscreen notification browser for Phoenix / DankMaterialShell: a live flow
of every notification on the right, six user-defined filtered categories on
the left — three across, two down — and a search bar that narrows all of them
at once.

## Layout

![The Notification Panel: the six category tiles on the left, still empty before any filter is assigned, the full flow on the right, and the search bar along the bottom](docs/panel.png)

The schematic, with all six category slots filled — four equal columns, the
flow taking the last one:

```
┌──────────────┬──────────────┬──────────────┬──────────────┐
│  category 1  │  category 2  │  category 3  │     Flow     │
│              │              │              │   (every     │
├──────────────┼──────────────┼──────────────┤ notification,│
│  category 4  │  category 5  │  category 6  │    newest    │
│              │              │              │    first)    │
└──────────────┴──────────────┴──────────────┴──────────────┘
                  [        search…        ]
```

(The screenshot above is from the earlier two-across layout.)

The right column always shows every notification, newest first, narrowed only
by the search bar. Each of the six left tiles is empty until you assign it a
filter; a filled tile shows its own scrollable flow of just the notifications
that match, further narrowed by the same search bar.

Chat Manager cards use the same colours as Notification Line. The service
and the displayed chat or group name set the colour. Everyone in a group
shares it, even as the unread count changes.

Every card shows its full app name, age, title and body, wrapped rather than
clipped to a line or two — nothing is truncated, so there's never a "…"
hiding the rest of a notification. DMS's text elides by default, so each of
those texts turns that off and wraps instead, breaking inside a word only when
one word (a URL, a path) is wider than the card; the app name and age share
one wrapping line instead of two texts competing for the width. A card whose notification carries a real photo (as
opposed to just an app-icon-sized avatar) also gets a larger image preview
beneath the text, shown in full (never cropped) up to 220px tall.

**Alt+j** / **Alt+k** move a single shared row index down/up — every
container (all six category tiles and the flow) highlights and scrolls to
that same index at once, so pressing Alt+j once moves the highlight down a
row in all seven lists simultaneously rather than navigating one at a time.
A container with fewer rows than the shared index just stays pinned at its
own last row once the others move past it.

## Filter syntax

Two different filter inputs exist, for two different situations.

**Categories** get a small rule builder, not a text field: each category is a
list of conditions, all of which must match (AND). Every condition picks a
**field** (Any field, Title, Content, App, Urgency), a **mode** (Include /
Exact match / Exclude), and a text value — e.g. field `App`, mode `Include`,
text `whatsapp`. "Add condition" appends another row; the live match count
under the rows updates as you type, before you save.

**The search bar** stays free text, for quick one-off narrowing on top of
whatever categories are already filtering. Whitespace-separated tokens are
ANDed together:

| Token | Matches |
|---|---|
| `whatsapp` | bare term — title, body, or app name |
| `title:whatsapp` | title/summary only |
| `app:signal` | app name only |
| `body:"good morning"` | quoted phrase, any field with spaces |
| `urgency:critical` | `low`, `normal`, or `critical` |
| `-app:spotify` | negation — excludes a match |

A category's conditions and the search bar combine with AND: a category
matching app `whatsapp` with `meeting` typed in the search bar shows only
WhatsApp notifications that also mention "meeting".

## Data source

Everything is read from `NotificationService.historyList` — the same
persisted, capped list (`SettingsData.notificationHistoryMaxCount`, default 50)
the shipped Notification Center's History tab renders from. It survives shell
restarts and needs no polling: the panel is a pure binding over that list, so
new notifications appear the instant they arrive.

Deleting a card (the × on hover) calls `NotificationService.removeFromHistory(id)`
— the same call the shipped history view uses — so it also disappears from
every other view of the same list.

**Not covered:** invoking a live notification's action buttons (reply, open
app, etc.) requires the transient `Notification` object from
`NotificationService.notifications`/`allWrappers`, which disappears once the
sender's connection closes. This panel is a browse-and-filter surface over the
persisted history, not a replacement for the popup/action flow — pair it with
the shipped Notification Center if you need to act on a still-live
notification.

## Categories

Stored under the plugin id via `PluginService.savePluginData` — an array of 6
slots, each `null` or `{ name, conditions: [{ field, mode, value }, ...] }`.
Click an empty tile to add one; the pencil/trash icons on a filled tile edit
or remove it. Editing happens inline, in the tile itself, and the whole form
scrolls if a category ends up with more conditions than fit.

Categories saved before this rule builder existed (a single free-text
`filter` string) still load and still match exactly what they matched before
— `migrateCategory()` in `filters.js` turns each token of the old string into
its own condition when the panel loads them: `title:whatsapp` becomes a
`Title / Include` row, `-app:spotify` an `App / Exclude` row, a bare word an
`Any field / Include` row. The converted form is saved the next time that
category is edited.

## Install

The plugin is not installed automatically. Symlink `notificationPanel` into
`~/.config/DankMaterialShell/plugins/` and enable it:

```sh
ln -sfn "$PWD/notificationPanel" ~/.config/DankMaterialShell/plugins/notificationPanel
SHELL_PATH=$(quickshell list --all | grep -A1 "^Instance" | grep "Config path:" | head -1 | sed 's/.*Config path: //')
quickshell -p "$SHELL_PATH" ipc call plugin-scan scan
quickshell -p "$SHELL_PATH" ipc call plugins enable notificationPanel
```

Then add the **Notification Panel** widget to the bar under Settings → DankBar
— its pill shows a live count badge — or bind the IPC call below to a key.

## Usage

```sh
quickshell -p <shell-path> ipc call notificationPanel toggle   # also: open, close, status
```

`status` reports whether the panel holds keyboard focus (`keyboard=ready`)
and specifically whether the search field does (`search=focused`), useful
when debugging compositor focus behaviour.

The search bar takes keyboard focus automatically on open, so typing starts
filtering immediately. **Esc** closes from anywhere, including while typing;
**q** also closes, but only when the search field isn't focused (otherwise
it'd just be typed as a search character). In the search field and in a
category's filter text, **Ctrl+W** deletes the word before the cursor and
**Ctrl+U** clears the whole field — the shell's editing keys, which Qt's
`TextInput` does not bind that way (its own Ctrl+U also copies what it
deletes); **Ctrl+Z** puts either back. **Alt+j** / **Alt+k** move the shared row highlight
down/up across every container at once, live regardless of search focus
since the combo never types a character.

## Implementation notes

This plugin follows the same two non-obvious rules as `systemPanel` (see its
README for the detail): a `PanelWindow` declared inline inside a
`PluginComponent` never becomes a layer surface — it has to come from a
`LazyLoader` — and on Hyprland the shell ignores layer-shell exclusive
keyboard focus in favour of `hyprland_focus_grab`, so the window mirrors the
shell's own `KeyboardFocus` policy plus `DankFocusGrab` rather than hardcoding
`WlrKeyboardFocus.Exclusive`.

Unlike `systemPanel`, there are no background processes here at all —
`NotificationService.historyList` is a live QML property, so every tile is
just a filtered/sorted binding over it. No polling. The one timer is the
clock every card's "x minutes ago" is measured against, re-read when the panel
opens and every 30 seconds while it stays open, and stopped while it is
hidden.

`exclusionMode: ExclusionMode.Ignore` + `WlrLayershell.exclusiveZone: -1` make
the panel a true fullscreen overlay that draws over the bar, rather than
reserving space below it.

The window's `LazyLoader` stays **permanently active** — unlike the usual
plugin pattern of tying `active` to the open/closed state. With up to 50
history rows rendered across the flow and category tiles (each pulling an
icon through `DankCircularImage`), destroying and rebuilding that tree on
every open was the actual cause of the panel feeling slow to appear. Now the
daemon loads it once and the window's own `open` property just maps/unmaps
the surface; reopening is instant. The tradeoff is that the tree — and its
image cache — stays resident in memory for as long as the plugin is enabled,
not just while the panel is visible.

**`DankTextField.activeFocus` is not the inner field's focus.** `DankTextField`'s
own root is a plain `Rectangle`, not a `FocusScope`, so it never reports
`activeFocus = true` itself even while its inner `TextInput` visibly has the
cursor and the focus ring is showing — a `FocusScope` is required for a
wrapper to reflect a focused child's state at all. Reading
`searchField.field.activeFocus` is a trap: it silently evaluates to `false`
forever, which both makes a `keyboard=ready`-style status check lie and
makes any `!field.activeFocus` guard (e.g. "close on `q` unless typing")
fire unconditionally. `SearchBar.qml` instead forwards the real state via
`DankTextField`'s own `focusStateChanged(bool)` signal into a plain
`hasFocus` property — use `searchField.hasFocus`, not
`searchField.field.activeFocus`.

**The Alt+j/k "move together" scroll isn't a ListView `currentIndex`** —
each container is a plain `Column` of `NotificationRow`s inside a
`DankFlickable` (rows have variable height now that nothing's truncated, so
a fixed-height list view wouldn't fit this well). `rownav.js`'s
`scrollRowIntoView()` reads the target row's actual `y`/`height` off
`Repeater.itemAt(index)` and nudges `flickable.contentY` only as far as
needed to bring it fully into view — the same "contain" style scroll
`wallpaperSearch`'s grid navigation uses, just computed from a repeater
instead of a `GridView`'s built-in `positionViewAtIndex`. Both
`CategoryTile` and `FlowColumn` take a `currentRowIndex` prop and react to
it identically; the window is the only thing that owns the shared index.
