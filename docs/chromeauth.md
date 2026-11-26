# chromeauth

`chromeauth` is the delta this project applies to upstream `mcp-grafana`: a
Playwright login that mints a user's Grafana session and injects it into every
API request.

- **Login** opens Chromium at `<GRAFANA_URL>/login/generic_oauth`, waits for
  Grafana to set `grafana_session` (up to 5 minutes), and stores it with every
  other Grafana-domain cookie (`_oauth2_proxy*`, `grafana_session_expiry`). The
  cache is `~/.config/mcp-grafana-chromeauth/session.json`, mode 0600, and the browser
  profile lives next to it.
- **Transport** adds those cookies to every request, persists rotations, and
  calls `POST /api/user/auth-tokens/rotate` when Grafana answers a due session
  with a bare 401 (single retry).
- **Lazy login**: stdio/HTTP servers mint on the first Grafana request, never
  at startup.
- **Redirects are dead sessions.** A proxy-fronted Grafana answers an expired
  session with a 302 to the IdP; the keeper re-mints on a redirect instead of
  waiting for a 401.
- **Keeper** (`--chrome-auth-keeper`) runs instead of the MCP server: one
  long-lived browser, pings each URL every 5 minutes, persists rotations and
  re-mints a dead session (silently while the IdP session in the profile is
  alive; one interactive login per keeper start otherwise). The server re-reads
  the cache per request, so it adopts the keeper's mints without a restart.

Minting needs a visible browser: set `CHROMEAUTH_HEADED=1` (the wrapper's
default). A headless fresh login cannot complete — the IdP needs interaction.

## Requirements

- A Grafana with a generic-OAuth login route (`/login/generic_oauth`). SAML-only
  or local-login-only instances are not handled by this patch.
- Cookie name `grafana_session` (Grafana default). Reverse proxies in front may
  set additional required cookies; they are persisted automatically because
  every Grafana-domain cookie is cached, not just the session one.
- Playwright downloads its driver (~130 MB) and Chromium (~400 MB) into
  `~/.cache` on first login — once per machine.

## Deployment notes

- Some instances sit behind an oauth2-proxy in addition to Grafana's own OAuth;
  the extra `_oauth2_proxy*` cookies are required and are cached automatically
  (every Grafana-domain cookie is stored, not only `grafana_session`).
- Session lifetimes differ per deployment: Grafana rotates `grafana_session`
  every `token_rotation_interval_minutes` (default 10) and the cookie's
  `grafana_session_expiry` gives the absolute deadline. Short lifetimes are why
  the keeper runs by default in the wrapper: it pings, persists rotations and
  re-mints instead of waiting for a user-visible 401.

## Using it for another Grafana

Only configuration changes:

```bash
GRAFANA_URL=https://grafana.example.com
MCP_GRAFANA_PORT=8775   # any free loopback port
MCP_GRAFANA_CACHE=~/.config/example/grafana-session.json
MCP_GRAFANA_KEEPER_INTERVAL=5m
```

Put them in the env file (or export) and run `bin/mcp-grafana-chromeauth up`. A
deployment with a different IdP (Entra, Keycloak, …) needs no code change as
long as the login route is generic OAuth and the session cookie is
`grafana_session`.

## Maintenance

Upstream is never mirrored. `mcp-grafana.patch` applies to the tag in
`UPSTREAM`; `bin/mcp-grafana-check-upstream` proves it against newer tags, and
a release tag pins the validated pair. See the README.
