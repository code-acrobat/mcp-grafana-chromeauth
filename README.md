# mcp-grafana-chromeauth

**Use Grafana from your coding agent with your own SSO login — no service
accounts, no shared tokens.**

A drop-in [Grafana MCP](https://github.com/grafana/mcp-grafana) server that
authenticates the way a human does: it opens a browser once, completes SSO, and
keeps your Grafana session alive in the background.

- Works against SSO-only Grafana (Keycloak, Entra, any generic OIDC)
- Survives reverse-proxy deployments — extra oauth2-proxy cookies are cached too
- One local server on `127.0.0.1:8775`, read-only by default
- Prebuilt Linux/macOS binaries (amd64/arm64), checksum-verified, no Go needed
- Nothing to change on the Grafana side

## Quickstart

```bash
git clone https://github.com/code-acrobat/mcp-grafana-chromeauth.git
cd mcp-grafana-chromeauth
bin/mcp-grafana-install
mkdir -p ~/.config/mcp-grafana-chromeauth
echo 'GRAFANA_URL=https://grafana.example.com' > ~/.config/mcp-grafana-chromeauth/env
bin/mcp-grafana-chromeauth up
```

Complete the SSO window once. Then point your MCP client at it:

```json
"grafana": { "type": "remote", "url": "http://127.0.0.1:8775/mcp" }
```

`bin/mcp-grafana-chromeauth status` reports the server, the keeper, and a real
`/api/user` ping — not just a cached timestamp.

## Why this exists

Upstream only accepts service-account tokens. On an SSO-only Grafana — and
especially where a per-user access policy rules out shared accounts — that
leaves you out.

This project adds the missing piece without becoming a fork: the delta is one
patch against a pinned upstream tag, and every release is built in CI from
upstream + patch. You get upstream's tools and dependency fixes, plus a login
that is yours. `chromeauth` mints the session cookie from a real browser,
caches it (`0600`), rotates it in place, and re-mints it inside a long-lived
keeper browser when it dies — so a day of agent work costs one interactive
login, not one per request.

## Configuration

`GRAFANA_URL` is required. Everything else has a default:

| variable | default | purpose |
|---|---|---|
| `GRAFANA_URL` | — | Grafana base URL |
| `MCP_GRAFANA_PORT` | `8775` | MCP listener (healthz is port+1) |
| `MCP_GRAFANA_CACHE` | `~/.config/mcp-grafana-chromeauth/session.json` | session cache + browser profile |
| `MCP_GRAFANA_READONLY` | `true` | upstream read-only profile (`--disable-write`) |
| `MCP_GRAFANA_ENABLE_WRITE_TOOLS` | — | comma-separated write tools to keep under the read-only profile |
| `MCP_GRAFANA_ENABLE_QUERY` | `false` | keep raw-SQL query tools (`--enable-query`) |
| `MCP_GRAFANA_CONFIG` | — | upstream tool-profile YAML (`--config`) |
| `MCP_GRAFANA_GUARDRAIL_MODE` | `enforce` | Prometheus + Loki query cost guardrails (`off`, `shadow`, `enforce`) |
| `MCP_GRAFANA_REQUIRE_SELECTIVE_LABELS` | `false` | require a positive label constraint on PromQL selectors |
| `MCP_GRAFANA_KEEPER` | `true` | run the session keeper with the server |
| `MCP_GRAFANA_KEEPER_INTERVAL` | `5m` | keeper ping interval |
| `CHROMEAUTH_HEADED` | `1` | visible browser for the first login (`0` = headless) |

Put them in `~/.config/mcp-grafana-chromeauth/env` (sourced by the wrapper) or
export them. The login works with any generic-OAuth Grafana; the session cookie
must be `grafana_session` (Grafana's default).

## Maintenance and releases

The wrapper and installer come from the clone (`main`); release tags pin the composed binary.

A scheduled workflow checks the newest upstream tag daily: if the patch still
applies and the full test suite passes, it bumps the pin, tags
`<upstream>-chromeauth.<n>` and publishes a release. A patch conflict is the
only manual step.

- Install a specific tag: `bin/mcp-grafana-install v2.4.0-chromeauth.1`
- Roll back the same way, then `bin/mcp-grafana-chromeauth down && up`
- How the login/keeper works: [docs/chromeauth.md](./docs/chromeauth.md)
- Internals, conflict playbook, release checklist: [AGENTS.md](./AGENTS.md)

## Build from source / tests

```bash
bin/mcp-grafana-build     # CGO off, static; needs Go and network
tests/run.sh              # offline
```

## License

Apache-2.0, see [LICENSE](./LICENSE) and [NOTICE](./NOTICE). Not affiliated with
Grafana Labs; "Grafana" is their trademark.
