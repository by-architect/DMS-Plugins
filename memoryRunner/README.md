# Memory Runner

Type `mem ` in the launcher to see the processes using the most memory.
Add a name or part of a command line to filter the list, such as `mem firefox`.

| Action | Result |
|---|---|
| Enter | Ask the selected process to exit |
| Right-click | Stop it, force it to stop, or copy its process ID or command line |

Results show the amount of memory in use, the share of system memory,
processor use, the user and the process ID. The list sorts by resident
memory, the amount currently in physical memory. Shared memory can appear
in more than one process.

## Setup

Install [Process Runner](../processRunner/) and Memory Runner
[from the same clone](../README.md#from-a-clone). Enable both in
**Settings → Plugins → All**.

The two launchers share one process list. Process Runner checks the command
again before stopping anything and refuses to stop the shell itself.
Use its settings to change the paths to `ps` and `kill`. Memory Runner has
its own trigger and result count, which defaults to 15.

To keep process actions out of ordinary app searches, turn off both
launchers under **Settings → Launcher → Plugin visibility**. Their triggers
still work.
