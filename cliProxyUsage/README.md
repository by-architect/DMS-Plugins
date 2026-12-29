# CLIProxyAPI Usage

A DankMaterialShell bar widget for Claude and Codex accounts on CLIProxyAPI v8.
The ring shows the percentage left, matching the management panel. Click it
to see both amounts. For example, 38% used means 62% left. Turn off **Show
remaining quota** to show usage on the bar instead.

## Setup

1. Install the plugin [from a clone](../README.md#from-a-clone) and enable **CLIProxyAPI Usage** under **Settings → Plugins**.
2. In the plugin settings, check the server address before adding the password. The default is MatrixProject's mjolnir at `http://100.70.50.1:8017`. Use HTTPS, localhost or a trusted private tunnel.
3. Put the CLIProxyAPI web panel password alone on one line in `~/Projects/DMSPlugins/secrets/cliproxyapi-management.txt`. Restrict the file to your user with matching read and write permissions (`0600`). You can change the file path in settings.
4. Add **CLIProxyAPI Usage** under **Settings → DankBar**.

The server needs management access enabled for this machine. MatrixProject
uses the `cliproxyapi-management` vault entry for this password. The key for
model requests has different permissions. The widget needs Bash, curl and jq.

### If the widget disappears after a restart

Open **Settings → Plugins → All** and search for **CLIProxyAPI Usage**.
The default **Enabled** filter hides disabled plugins. If the entry is
missing under **All**, check that `~/.config/DankMaterialShell/plugins/cliProxyUsage/plugin.json`
is readable. Restore the [link to your clone](../README.md#from-a-clone)
if needed, then run these commands on the desktop.

```sh
dms ipc call plugin-scan scan
dms ipc call plugins enable cliProxyUsage
```

If the plugin is enabled but the widget is still missing from the bar,
add it under **Settings → DankBar**. Your existing password file can stay in place.

## Reading the widget

- Click the ring to see the account, reset countdowns and recent activity.
- Each account tab shows the five-hour quota when available. If that limit is missing or has expired, the tab and bar show the weekly quota marked **7d**.
- **Auto** follows the account with the highest five-hour usage. When no five-hour limit is active, it follows the highest weekly usage. Select a tab to keep a specific account on the bar. Accounts from the same provider show the end of their account index.
- The tick marks the share of time left, or time elapsed in usage mode. An arrow appears when usage is at least five percentage points ahead of elapsed time. It points down for quota left and up for quota used. Turn off **Show usage pace** to hide the ticks, arrows and pace labels.
- Hover over a bar to see successful and failed requests in that interval. Model rows show the last subscription quota seen on a request to each model. These percentages can share a limit.
- Right-click the pill or use the refresh button to check immediately. Automatic checks run every two minutes by default and pause after an access denial. Refresh after correcting the password.

## Where the numbers come from

The widget reads `GET /v8/management/credentials` once per check, shared
across monitors. The helper passes the password to curl over standard input
and filters the response before sending it to the widget. It makes no model
requests. The server's usage queue removes entries on read, so the widget
leaves it untouched and shows request counts in place of token and cost history.

**Checked** is the last successful server check. **Observed** is when the
provider last reported the quota through the proxy. Quotas can lag activity
outside the proxy. If no current limit is available, the bar shows a dash
until the next observation. A failed check marks the last reading with an exclamation mark.
