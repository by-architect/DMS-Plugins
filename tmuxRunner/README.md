# Tmux Runner

A DankMaterialShell launcher plugin. Type `tmux <query>` to find a running
tmux session by name and attach to it, or type a name that doesn't exist yet
to create one.

```
tmux            →  lists every running session, plus configured SSH hosts
tmux dms        →  sessions matching "dms"
tmux prod       →  existing sessions on prod and “New session on prod”
tmux new-thing  →  no session named that → offers "Create \"new-thing\""
```

For a host named prod in [SSH Hosts](../sshManager/), choose **New session on prod**
to run `ssh -t prod 'tmux new-session'`. The remote tmux server assigns a
number to each new session. Detach with `Ctrl+B`, then `d` using the default
tmux keys. The session stays on prod when the SSH connection closes.

To return, search for `tmux prod` and select **prod / 0** for session 0.
The launcher lists sessions it can discover over SSH. **New session on prod**
stays available even if you have an older local session named `ssh-prod`.
**Create "prod"** creates a local session.

## Install

```sh
ln -s "$PWD/tmuxRunner" ~/.config/DankMaterialShell/plugins/tmuxRunner
```

The shell picks it up on its own. Enable **Tmux Runner** under Settings →
Plugins.

## Behavior

- Sessions are listed via `tmux list-sessions`, which doesn't depend on the
  query — it's the same command every time, filtered client-side. So instead
  of a per-keystroke search, the list is polled (throttled to once per
  second) and `getItems()` always answers from cache. First call after
  enabling shows "Loading tmux sessions…" until that first poll lands.
- Attaching or creating opens a terminal running `tmux attach-session` /
  `tmux new-session`, since both need an interactive TTY that can't run
  inside the launcher itself.
- If the query does not exactly match a local session, a **Create …** row
  appears below matching sessions and hosts.
- Right-click a local session for **Copy session name** or **Kill session**.
- With no sessions or hosts available, the launcher shows a status row.
- The launcher checks saved hosts for running tmux sessions over SSH, one
  host at a time while the launcher is in use. Checks are spaced at least
  20 seconds apart. After you start a session, the launcher checks that
  host again the next time it opens.
- Background checks use the SSH key or agent. For password login, checks
  require a password stored in SSH Hosts and `sshpass` on PATH. The
  password goes to `sshpass` through its environment. If a check fails,
  you can still choose **New session on prod**.
- Both creating and attaching open an interactive SSH connection using
  the saved user name, port and identity file. SSH prompts you for a
  password when needed.
- DMS also asks launcher plugins for results on plain searches typed
  *without* a trigger, unless the plugin is switched off under **Settings →
  Launcher → Plugin visibility**. Left on, anything typed into the launcher
  lists matching sessions and hosts, adds a `Create "<whatever you typed>"`
  row, and counts as "in use" for the SSH probes above — not just
  `tmux <query>`. Switching Tmux Runner off there keeps all of that behind
  the trigger.

## Settings

| Setting | Default | Notes |
|---|---|---|
| Trigger | `tmux ` | Trailing space stops it firing on unrelated words |
| tmux binary | `tmux` | Local tmux program, with the full path if needed |
| Terminal | `ghostty` | Whatever terminal you actually use |
| Terminal exec flags | *(blank = auto-detect)* | Only needed if your terminal isn't in the built-in list below, or needs different flags |

Auto-detected terminals (blank flags field): ghostty, kitty, alacritty, foot,
wezterm, gnome-terminal, xterm, konsole, st, terminator, xfce4-terminal.
Anything else falls back to `-e`, which covers most others too. If yours
needs something specific, set it directly — e.g. `start --` for a terminal
that only accepts that form.

## Requirements

`tmux`, and a terminal emulator that can run a command via a flag (`-e`, or
similar). A startup check verifies both the configured tmux binary and the
configured terminal are on PATH before the trigger goes live, and says which
one is missing if not.

For remote sessions, install `ssh` locally and make sure `tmux` is on the
remote command path. You can check with `ssh prod 'tmux -V'` using your
host's SSH address. Only background discovery on password-authenticated
hosts needs `sshpass`.
