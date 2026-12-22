.pragma library

function args(host, options, expandTilde) {
    const argv = ["ssh"].concat(options);
    if (host.port && String(host.port) !== "22")
        argv.push("-p", String(host.port));
    if (host.authMethod === "key" && host.identityFile)
        argv.push("-i", expandTilde(host.identityFile));
    argv.push("--", host.username ? host.username + "@" + host.host : host.host);
    return argv;
}

function sessionArgs(host, name, expandTilde) {
    // SSH passes the command to the remote shell. Quote the exact target,
    // including names with spaces, quotes and shell punctuation.
    const command = name
        ? "tmux attach-session -t '=" + String(name).replace(/'/g, "'\\''") + "'"
        : "tmux new-session";
    return args(host, ["-t"], expandTilde).concat([command]);
}
