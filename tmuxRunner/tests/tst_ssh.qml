import QtQuick
import QtTest
import "../ssh.js" as Ssh

TestCase {
    name: "TmuxRemoteSessions"

    function test_create_on_host_with_its_own_terminal() {
        const host = { host: "dev.example", username: "sam", port: 2200, authMethod: "key", identityFile: "~/work key" };
        const argv = Ssh.sessionArgs(host, undefined, path => path.replace("~", "/home/sam"));
        compare(argv, ["ssh", "-t", "-p", "2200", "-i", "/home/sam/work key", "--", "sam@dev.example", "tmux new-session"]);
    }

    function test_password_host_is_interactive() {
        const host = { host: "work", port: "22", authMethod: "password", identityFile: "unused" };
        compare(Ssh.sessionArgs(host), ["ssh", "-t", "--", "work", "tmux new-session"]);
    }

    function test_attach_uses_exact_session_name() {
        const host = { host: "work" };
        compare(Ssh.sessionArgs(host, "0"), ["ssh", "-t", "--", "work", "tmux attach-session -t '=0'"]);
        compare(Ssh.sessionArgs(host, "Sam's $work | dev").pop(), "tmux attach-session -t '=Sam'\\''s $work | dev'");
    }

    function test_probe_stays_noninteractive() {
        const host = { host: "work", port: "2022" };
        compare(Ssh.args(host, ["-o", "BatchMode=yes"]), ["ssh", "-o", "BatchMode=yes", "-p", "2022", "--", "work"]);
    }
}
