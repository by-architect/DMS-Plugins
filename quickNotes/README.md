# Quick Notes

Jot a task down without waiting for anything: a keybind opens a card with a
field at the bottom and your tasks as lines above it, newest nearest to the
field. Quick Notes opens your starting Nextcloud task list (`main` by
default) and keeps it in sync in the background.

```
┌────────────────────────────────────────────────────────────┐
│ ✎ Quick Notes  main · 2 open                    ⟳   ✕      │
│   Synced 2 min ago                                         │
│   [All]  [Errands]  [Home]                                 │
│                                                            │
│   ○ call the bank                                    3d    │
│     about the card renewal                                 │
│     [Errands]                                              │
│   ◉ buy milk  (done: struck through, dimmed)         1h    │
│     [Errands] [Home]                                       │
│ ┌────────────────────────────────────────────────────────┐ │
│ │ ○ dentist, Thursday                           ☁   now  │ │  ← selected (Ctrl+K)
│ └────────────────────────────────────────────────────────┘ │
│ ┌────────────────────────────────────────────────────────┐ │
│ │ + Type to search · Enter saves a new task              │ │
│ └────────────────────────────────────────────────────────┘ │
│  Enter save · Shift+Enter new line · Alt+H/L tags · …      │
└────────────────────────────────────────────────────────────┘
```

## Opening it

Bind the IPC call to a key under **Settings → Keybinds → Add → Spawn**:

```sh
dms ipc call quickNotes toggle
```

Esc closes it, and so does a click outside the card. Your draft is still
in the field next time, with **All** tags selected.

## Search and tags

Type in the task field to search as you write. Each word can appear in the
title or notes, even on tasks completed long ago. Capitals and accents don't
matter, so `istanbul` finds “İstanbul” and `cay` finds “çay”. A slash is
ordinary text.

The first match above the field is selected. Type `dentist` and press
`Ctrl+Enter` to mark the match done. Pressing `Enter` alone saves a new
task, even when there's a match. `Ctrl+U` clears the field.

Tags from Nextcloud Tasks appear as chips under each task. Click a chip
above the list or use `Alt+H` and `Alt+L` to cycle through **All** and the
tags in alphabetical order. Typing narrows the list within the selected
tag. Saving a new task returns to **All** so you can see it. Set tags in
Nextcloud Tasks.

## Switching lists and hiding completed tasks

Press `Ctrl+N` for the next Nextcloud task list or `Ctrl+P` for the previous
one. The lists wrap in alphabetical order. The header shows the current
list and its position. Press `Ctrl+R` to refresh the lists after adding or
renaming one in Nextcloud.

If Quick Notes is still finding your lists, the shortcut waits for them.
Press `Esc` to cancel the switch or wait for the new list name before saving.

Switching lists keeps your draft, resets the tag filter to **All** and
searches the new list. Press `Enter` to save there. Each list keeps its own
tasks and unsent changes, even offline and across restarts. Reopening the
window keeps the current list. Restarting the plugin opens the starting list.

Press `Ctrl+H` to hide every completed task, including search results and
tasks you just finished. Press it again to restore the usual time limit
and search results. This filter applies across lists until you switch it
off or restart the plugin. Finish or cancel an edit before using these keys.

## Keys

The field keeps the keyboard while you move the highlight with Ctrl+J/K.
Ctrl+Enter, Ctrl+Delete, Ctrl+E, Ctrl+O and Ctrl+Shift+C act on the highlighted
task. With none highlighted, Ctrl+E, Ctrl+O and Ctrl+Shift+C take the newest.

| Key | Does |
|---|---|
| `Enter` | save what is typed as a new task |
| `Shift+Enter` | a new line: the first line is the task's title, the rest its notes |
| `Ctrl+K` / `Ctrl+J` | move the selection up / down; down from the bottom task is back to the field |
| `Ctrl+N` / `Ctrl+P` | next / previous Nextcloud task list |
| `Ctrl+H` | hide completed tasks or return to the usual view |
| `↑` / `↓` | the same, while the field is empty |
| `Alt+H` / `Alt+L` | move to the previous / next tag, wrapping through **All** |
| `Ctrl+Enter` | mark the selected task done, or not done again |
| `Ctrl+E` | edit the selected task — with nothing selected, the newest: its title, and its notes on the lines after, go into the field, and whatever was typed there waits |
| `Enter`, while editing | save the change (left blank, or unchanged, nothing changes) and give the field back what was in it |
| `Esc`, while editing | leave the task as it was |
| `Ctrl+O` | open the selected task's saved link or its first link in the text |
| `Ctrl+Shift+C` | copy the selected task — with nothing selected, the newest: its title, and its notes on the lines after |
| `Ctrl+W` / `Ctrl+U` | delete the word before the cursor / everything in the field (`Ctrl+Z` puts either back) |
| `Ctrl+Delete` | delete the selected task (with nothing selected, it is the field's own delete-next-word) |
| `Ctrl+Z` | while "Deleted … — Ctrl+Z brings it back" shows (8 seconds), bring the deleted task back; otherwise the field's own undo |
| `Ctrl+R` | sync now, refresh the available lists and retry refused changes |
| `Esc` | leave an edit, reset the tag filter, drop the selection, then close |

Clicking works too: a task's circle marks it done, the ✕ that shows on hover
deletes it, and clicking a task selects it.

## Links

The open button and `Ctrl+O` use the task's saved web address (the calendar
`URL` field). Without one, they use the first link in the title or notes.
Click any individual link in the text to open that one instead. Quick Notes
closes unless you're editing a task.

Links from `matrix.to` and `app.element.io` open existing Matrix rooms in
Chats. A message link selects that message, so a mail task opens the email
even when its body contains other links. Chats can fetch older messages
from Matrix. If the message is unavailable, the room stays open with a notice.

Other web addresses, including `www.` links, open with `xdg-open`. The same
applies when Chats is unavailable or the room is unknown. Following a link
never joins a room automatically.

## Nothing waits on the network

- **Opening** shows the list as it was at the last sync, straight from the
  plugin's state file. Opening the window never starts a sync.
- **The list is read** in the background: shortly after the shell starts, then
  every 5 minutes (a setting), and when you press `Ctrl+R`. When nothing in the
  list has changed, that costs one small request: the list's ctag is compared
  and nothing more is fetched.
- **Every change you make** — a new task, an edit, done, not done, deleted —
  is in the list at once and sent on its own a moment later. A task waiting to reach the
  server has a small ☁ next to it.
- **Offline**, changes wait in a queue, which survives a restart, and are sent
  when the server answers again: retried after 15 s, 30 s, 1 min, … up to the
  sync interval, and at once when the network comes back.
- **A delete** is sent 8 seconds after you make it, so `Ctrl+Z` can still take
  it back.

Several changes to the same task before it is sent are merged: a task typed
and marked done goes up as one task already done; one typed and corrected goes
up corrected; one edited and marked done goes up as one change; one typed and
deleted never goes up at all, and an edit changed back to what was there
sends nothing.

### When someone else changed it too

Marking a task done changes three properties — `STATUS`, `COMPLETED` and
`PERCENT-COMPLETE`, as Nextcloud Tasks writes them — and the timestamps; an
edit changes `SUMMARY` and `DESCRIPTION` (the title and the notes). Everything
else in the task (its due date, alarms, categories, subtask link, properties
some other app added) goes back exactly as it came.

The change is sent with `If-Match` on the ETag it was read with. If the task
was changed elsewhere in the meantime — marked done on your phone, say — the
server refuses it with 412; the task is read again and the change made on top
of the new version, so neither is lost. (Two edits of the same title are the
one place one wins: the one sent last.)

A change the server refuses for good (a list shared with you read-only, for
instance) is marked in red with the server's reason and stops holding up the
rest; `Ctrl+R` tries it again.

## Setting it up

Under **Settings → Plugins → Quick Notes**:

| Setting | |
|---|---|
| Nextcloud address | `https://cloud.example.com` — or the link of one list (Tasks or Calendar → … → Copy private link), which then is the list, whatever its name |
| User name | your Nextcloud login |
| App password | make one under Nextcloud's **Personal settings → Security → Devices & sessions → Create new app password** |
| Password file | instead of the app password above: a file holding it, such as an agenix or sops-nix secret; read again whenever it changes |
| Starting task list | the name or address name of the list to open at startup, `main` by default, ignoring case |
| Read the list every | 1–60 minutes, 5 by default |
| Keep done tasks in the list | for an hour, a day (default), a week, always, or never. Tasks you just finished stay visible until you close the window, switch lists or hide them with `Ctrl+H` |

The list is found the way CalDAV clients find one: from the address, through
Nextcloud's `remote.php/dav` (also under a subfolder install), your account,
and your calendars, to the one with that name that can hold tasks. When there
is none, the status line says so and names the lists there are. This plugin
does not make lists: make `main` in Nextcloud Tasks first.

Any other CalDAV server works the same way — Radicale, for one, is what the
tests run against. A server that does not send task data in a PROPFIND (Nextcloud
does) gets one GET per changed task instead.

A wrong password is not retried on the timer: Nextcloud throttles an address
that keeps failing to log in. It is tried again when you change the settings or
the password, or press `Ctrl+R`.

Until it is set up the list works on its own, kept on this machine; what you
add goes up once it is.

## Where your data lives

| What | Where | |
|---|---|---|
| Settings | `~/.config/DankMaterialShell/plugin_settings.json` | the address, user name, list and timings — no password |
| App password | `~/.local/share/DankMaterialShell/plugins/quickNotes/secrets.json` | created mode 0600 (written under `umask 077`, so never readable by anyone else even for a moment); never shown in the settings again |
| Lists and queues | `~/.local/state/DankMaterialShell/plugins/quickNotes_state.json` | the available lists and each visited list's tasks and unsent changes |

The password is kept out of the settings file because that file sits next to
every other plugin's settings — and on a system that manages it with
home-manager it ends up in the Nix store, readable by every user. For the same
reason, put the password in a password file rather than in your Nix config.

Requests go through Qt's own XMLHttpRequest inside the shell, so nothing needs
installing and the password travels in an HTTP header, never on a command line
where `ps` would show it.

## IPC

```sh
dms ipc call quickNotes toggle            # also: open, close
dms ipc call quickNotes add "buy milk"    # add a task without opening anything; \n starts its notes
dms ipc call quickNotes list              # the open tasks, oldest first
dms ipc call quickNotes sync              # sync now
dms ipc call quickNotes status            # server, list, counts, queue, last sync and error, window focus
```

## What it does not do

It writes titles, notes and done-ness, and changes a task's title and notes
(`Ctrl+E`). It does not set due dates or priorities, or make subtasks — do
that in Nextcloud Tasks. Subtasks
made there are shown, indented under their parent. A repeating task is marked
done as a whole.

## Tests

```sh
node tests/quicknotes.test.js          # iCalendar, WebDAV XML, the list's order and search,
                                       # the sync engine against an in-memory Nextcloud,
                                       # and the window's keys pressed for real under qmltestrunner
node tests/quicknotes.test.js --live   # plus the sync against a real CalDAV server (Radicale,
                                       # started on 127.0.0.1 and removed after), over node's
                                       # http and over Qt's XMLHttpRequest
```

`scripts/test-plugin-all.sh` in the project runs the first, and
`scripts/test-plugin-caldav.sh` the second. The window tests and the
XMLHttpRequest run use Quickshell's Qt test runner or another Qt 6 runner
in the Nix store. They are skipped if neither is available.
