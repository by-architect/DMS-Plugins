.pragma library

// Both launchers share one CPU-sorted snapshot. RSS is in KiB, precise
// enough to order processes that have the same rounded memory percentage.
function command(psBin) {
    return [psBin, "-eo", "pid=,user=,pcpu=,pmem=,rss=,args=", "--sort=-pcpu", "ww"];
}

function basename(path) {
    return path.substring(path.lastIndexOf("/") + 1);
}

function displayName(args) {
    if (args.startsWith("["))
        return args;
    return basename(args.split(/\s+/, 1)[0]) || "(unknown)";
}

function parse(text, psBin) {
    const selfName = basename(psBin);
    const out = [];
    for (const line of (text || "").split("\n")) {
        // Keep the full command line, including internal spaces, for the
        // identity check immediately before a signal.
        const m = /^(\d+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\d+)\s+(.+)$/.exec(line.trim());
        if (!m)
            continue;
        const display = displayName(m[6]);
        if (display === selfName)
            continue;
        out.push({
            pid: m[1], user: m[2], pcpu: parseFloat(m[3]) || 0, pmem: parseFloat(m[4]) || 0,
            rss: Number(m[5]), args: m[6], display
        });
    }
    return out;
}

function results(processes, query, byMemory, limit) {
    const q = (query || "").trim().toLowerCase();
    const matches = processes.filter(p => !q || p.args.toLowerCase().includes(q) || p.display.toLowerCase().includes(q));
    if (byMemory)
        matches.sort((a, b) => b.rss - a.rss || a.pid - b.pid);
    return matches.slice(0, Math.max(1, limit));
}

function memorySize(kib) {
    if (kib >= 1024 * 1024)
        return (kib / (1024 * 1024)).toFixed(2) + " GiB";
    if (kib >= 1024)
        return (kib / 1024).toFixed(1) + " MiB";
    return kib + " KiB";
}
