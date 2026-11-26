#!/usr/bin/env bash
# Offline tests for the shell helpers and the wrapper's no-config path. No network, no running server.
set -uo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/lib/tags"
. "$ROOT/lib/platform"
FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: want [$3] got [$2]"; FAIL=1; fi; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

tags_out=$(printf 'aaa\trefs/tags/v2.4.0\naaa\trefs/tags/v2.5.0-rc.1\naaa\trefs/tags/v2.3.0\naaa\trefs/tags/nightly\n' | stable_tags | tail -1)
check "stable tag wins over prerelease" "$tags_out" "v2.4.0"

empty=$(printf '' | stable_tags | tail -1)
check "no tags -> empty" "$empty" ""

check "asset linux/amd64"    "$(release_asset linux x86_64)"    "mcp-grafana-chromeauth_linux_amd64"
check "asset darwin/arm64"   "$(release_asset darwin arm64)"    "mcp-grafana-chromeauth_darwin_arm64"
if release_asset linux mips > /dev/null 2>&1; then echo "FAIL unsupported architecture accepted"; FAIL=1; else echo "PASS unsupported architecture rejected"; fi

status_out=$(MCP_GRAFANA_ENV=/nonexistent GRAFANA_URL= XDG_STATE_HOME="$TMP" bash "$ROOT/bin/mcp-grafana-chromeauth" status 2>/dev/null)
check "status without config reports unknown session" "$(printf '%s\n' "$status_out" | grep -c 'session     unknown')" "1"

flags() { MCP_GRAFANA_ENV=/nonexistent "$@" bash "$ROOT/bin/mcp-grafana-chromeauth" flags | tr '\n' ' '; }
G="--prometheus-guardrail-mode enforce --loki-guardrail-mode enforce "
check "flags default read-only"  "$(flags env)"                                              "--disable-write $G"
check "flags writable opt-out"   "$(flags env MCP_GRAFANA_READONLY=false)"                    "$G"
check "flags write tool list"    "$(flags env MCP_GRAFANA_ENABLE_WRITE_TOOLS=create_dashboard,update_dashboard)" "--disable-write --enable-write-tools create_dashboard,update_dashboard $G"
check "flags query opt-in"       "$(flags env MCP_GRAFANA_ENABLE_QUERY=true)"                 "--disable-write --enable-query $G"
check "flags profile config"     "$(flags env MCP_GRAFANA_CONFIG=/tmp/profile.yaml)"           "--disable-write --config /tmp/profile.yaml $G"
check "flags guardrails off"     "$(flags env MCP_GRAFANA_GUARDRAIL_MODE=off)"                "--disable-write --prometheus-guardrail-mode off --loki-guardrail-mode off "
check "flags guardrails shadow"  "$(flags env MCP_GRAFANA_GUARDRAIL_MODE=shadow)"             "--disable-write --prometheus-guardrail-mode shadow --loki-guardrail-mode shadow "
check "flags selective labels"   "$(flags env MCP_GRAFANA_REQUIRE_SELECTIVE_LABELS=true)"     "--disable-write $G--prometheus-guardrail-require-selective-labels "
if MCP_GRAFANA_ENV=/nonexistent MCP_GRAFANA_GUARDRAIL_MODE=bogus bash "$ROOT/bin/mcp-grafana-chromeauth" flags >/dev/null 2>&1; then echo "FAIL invalid guardrail mode accepted"; FAIL=1; else echo "PASS invalid guardrail mode rejected"; fi

if [ -x "$ROOT/bin/mcp-grafana-chromeauth" ] && [ -x "$ROOT/bin/mcp-grafana-install" ]; then echo "PASS scripts executable"; else echo "FAIL scripts not executable"; FAIL=1; fi

exit "$FAIL"
