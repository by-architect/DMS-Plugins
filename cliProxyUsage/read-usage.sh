#!/usr/bin/env bash
# Print only the fields the widget uses. Neither the management password nor
# the full credentials response should reach the shell's process list or logs.
set -uo pipefail

fail() {
    printf '{"error":"%s"}\n' "$1"
    exit 1
}

base=${1%/}
file=${2/#\~\//$HOME/}
[[ $base =~ ^https?://[^/@?#[:space:]]+(/v1)?$ ]] || fail "Enter the CLIProxyAPI server address in settings."
[[ -f $file && -r $file ]] || fail "Check the management key file in settings."
key=$(<"$file")
key=${key%$'\r'}
[[ -n ${key//[[:space:]]/} && $key != *[[:cntrl:]]* ]] || fail "The management key file must contain one password."
command -v curl >/dev/null && command -v jq >/dev/null || fail "Install curl and jq."

# Ignore curlrc, proxies and redirects. Give curl one header over stdin.
reply=$(printf 'Authorization: Bearer %s\n' "$key" |
    curl -q -s --noproxy '*' --globoff --connect-timeout 4 --max-time 12 \
        --header @- --write-out '\n%{http_code}' "${base%/v1}/v8/management/credentials") ||
    fail "Cannot reach CLIProxyAPI. Check the server address and network."

case ${reply##*$'\n'} in
    200) ;;
    401|403)
        printf '%s\n' '{"error":"Access denied. Check the management password and remote access, then refresh.","denied":true}'
        exit 1 ;;
    404) fail "The CLIProxyAPI v8 management endpoint is unavailable." ;;
    *) fail "CLIProxyAPI could not return usage data." ;;
esac

# Keep provider quota observations, never login data, tokens or file paths.
printf '%s' "${reply%$'\n'*}" | jq -ce '
    # Weekly-only Codex plans send a second, zero-length window with a
    # zero reset time. Drop the whole placeholder, even for model readings.
    def active_window($prefix):
        if (.[$prefix + "window-minutes"] | tostring) == "0" then
            with_entries(select(.key | startswith($prefix) | not))
        else . end;
    def observation: {observed_at, signals: (.signals // {} |
        with_entries(.key |= ascii_downcase | select(.key | test(
            "^(anthropic-ratelimit-unified-(5h|7d)-(utilization|reset)|x-codex-(primary|secondary)-(used-percent|window-minutes|reset-at|reset-after-seconds))$"))) |
        active_window("x-codex-primary-") | active_window("x-codex-secondary-"))};
    if (.files | type) != "array" then error("invalid response") else
        {accounts: [.files[] | select(.disabled != true and .status != "disabled") |
            {provider: (.provider // .type), auth_index, success, failed, unavailable,
             recent_requests: [(.recent_requests // [])[] | {time, success, failed}],
             quota: (.quota | observation),
             model_quotas: (.model_quotas // {} | map_values(observation))}]}
    end
' 2>/dev/null || fail "Unexpected response from CLIProxyAPI."
