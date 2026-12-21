# AGENTS.md

Guidance for agents working on this repository. User-facing documentation is
[README.md](./README.md); the login mechanism is in
[docs/chromeauth.md](./docs/chromeauth.md). This file covers the model, the
commands and how to change things safely.

## Model

- Upstream is **never mirrored**. `UPSTREAM` pins a tag; `mcp-grafana.patch` is
  the whole delta; `bin/mcp-grafana-build` composes them in
  `~/.cache/mcp-grafana-chromeauth/src`. Nothing upstream is committed here — no
  `go.mod`, no source tree.
- A release tag `<upstream>-chromeauth.<n>` is the supported pair (pin + patch).
  Users install tags; a newer upstream tag is advisory until the pin moves.
- The delta stays minimal: `chromeauth/` plus `cmd/mcp-grafana/main.go`,
  `mcpgrafana.go`, `go.mod`/`go.sum`. Anything else means the patch is drifting.

## Repo map

| path | what it is |
|---|---|
| `UPSTREAM` | upstream URL + pinned tag (`GRAFANA_REF`) |
| `mcp-grafana.patch` | the delta as one commit, generated against the pin |
| `bin/mcp-grafana-build` | compose pin + patch, build to `~/.local/bin/mcp-grafana-chromeauth` |
| `bin/mcp-grafana-install` | download a release asset for this platform, verify sha256 |
| `bin/mcp-grafana-check-upstream` | newer-tag check, compose proof, `--bump`, `--tag` |
| `bin/mcp-grafana-chromeauth` | `up` / `down` / `status`; server + keeper lifecycle |
| `lib/compose` | fetch a tag into the cache and apply the patch |
| `lib/tags`, `lib/platform` | stable-tag filtering, release asset names |
| `tests/run.sh` | offline tests for the helpers and the no-config path |
| `.github/workflows/` | `ci` (compose build/test), `upstream` (daily bump), `release` (tag → assets) |
| `docs/chromeauth.md` | login/cache/keeper mechanism, deployment notes |

## Commands

```bash
bin/mcp-grafana-build                     # source build (CGO off, static)
bin/mcp-grafana-install [tag]             # release install, checksum verified
bin/mcp-grafana-check-upstream --full     # 0 current, 10 bumpable, 3 conflict, 4 build/test fail, 2 offline
bin/mcp-grafana-check-upstream --bump --tag
bin/mcp-grafana-chromeauth up|status|down
tests/run.sh                              # offline, no server or network
```

## Upstream sync and conflicts

`upstream.yml` runs daily: newest **stable** tag (pre-releases filtered) →
`--full` (apply, `go build ./...`, `go test ./...`) → bump + tag + push +
dispatch `release.yml`. Conflict or failure opens one issue ("upstream bump needs
attention") and fails the run.

Playbook when the patch no longer applies:

```bash
TAG=v2.6.0
src=$(mktemp -d)
git clone --depth 1 --branch "$TAG" https://github.com/grafana/mcp-grafana "$src"
cd "$src"
git apply --reject /path/to/mcp-grafana.patch    # resolve the *.rej hunks
go build ./... && go test ./...
git add -A
git -c user.name="Joerg Meltzer" -c user.email="noreply@example.com" commit -m "chromeauth: add browser SSO login"
git format-patch -1 --stdout > /path/to/mcp-grafana-chromeauth/mcp-grafana.patch
```

Regenerate from a commit, not by hand: the `index` lines then match the new tag
and the next `git apply --3way` can merge context drift again. Finish with
`--bump --tag`, `bin/mcp-grafana-build`, and a push (tags only — that is what
users install).

Never auto-resolve a conflict: when upstream changed the same lines, a "clean"
3-way merge is the case that needs a human, not the one to automate.

## Release

- Tag prefix must match the pin; `release.yml` refuses otherwise and re-runs
  `go test ./...` before publishing (manual dispatches included).
- Assets: linux/darwin × amd64/arm64 plus `sha256sums.txt`; the installer
  verifies the checksum.
- Rollback is a tag: `bin/mcp-grafana-install <older-tag>`, then
  `bin/mcp-grafana-chromeauth down && up` (a newer binary restarts both at `up`).
- Obsolescence: upstream may grow native user login (issue #284 and PR #851
  were closed; PR #659 only forwards cookies). On every bump, check whether
  vanilla upstream can take a per-user session cookie; if it can, delete the
  patch and retire this repository.

## Gotchas

- One Playwright profile per cache dir. A concurrent mint loses on the profile
  lock; the server and keeper must not both mint at once.
- The first mint needs a visible browser (`CHROMEAUTH_HEADED=1`). Headless only
  works while the profile still carries IdP cookies.
- `grafana_session` is the real cookie; the hyphenated `grafana-session` is a
  decoy that 401/rotate responses set — it is persisted under its own name, never
  merged into the primary. Every Grafana-domain cookie is cached, which is what
  makes oauth2-proxy-fronted instances work.
- Grafana rotates `grafana_session` on `token_rotation_interval_minutes`
  (default 10); the keeper's 5-minute ping keeps short sessions alive.
- A proxy-fronted Grafana answers an expired session with a **302 to the IdP**,
  not a 401, and upstream's redirect guard turns that into an error. The keeper
  treats a redirect (or the guard's error) as dead and re-mints; without that,
  the keeper would keep a dead session forever.
- `stop_proc` waits up to 10 s; a Chromium holding the profile can still delay a
  keeper restart. `up` restarts server and keeper when the binary is newer.
- Ports 8775/8776 are defaults only; healthz is a separate loopback listener.
  `up` refuses to start over a foreign healthz.
- `mcp-grafana-install` downloads from `/releases/latest`; a release marked as
  pre-release would be skipped (this repo's tags are not marked).

## CI map

| workflow | trigger | runs |
|---|---|---|
| `ci` | push/PR, weekly | `bash -n`, `tests/run.sh`, compose + `go build ./...` + `go test ./...` |
| `upstream` | daily, manual | `--full`, auto bump/tag/push/release, `govulncheck` (pinned) on the composed tree |
| `release` | tag, manual dispatch | tag/pin guard, `go test ./...`, cross-build + checksums, `gh release create` |

CI is offline because the tests are; do not add tests that need a live Grafana.

The `upstream` scan is two different problems wearing one red X: **stdlib**
findings clear when `1.27.x` moves — every Go step sets `check-latest: true`,
without which `setup-go` reuses the runner's cached patch release indefinitely
(2026-12-13: three red runs, all Go 1.27.4 against findings fixed in 1.27.5; the
run's `go version` line names the toolchain) — while **module** findings live in
the delta only while upstream lacks the fixed version (`GO-2026-7052` needed
`x/net v0.64.0` in the patch until upstream v2.10.0 carried it).

## Change rules

- Do not weaken: sha256 verification, the stable-tag filter, the query-cost
  guardrails (`MCP_GRAFANA_GUARDRAIL_MODE=enforce`), the read-only
  default (`MCP_GRAFANA_READONLY`, `--disable-write`), the `stop_proc` wait, or
  the tag/pin guard. Writes are opt-in per tool, never a default.
- Keep deployment identifiers out of the repo: the Grafana URL belongs in
  `~/.config/mcp-grafana-chromeauth/env`, not in code, docs or defaults.
- Patch changes need `tests/run.sh` and `bin/mcp-grafana-check-upstream --full`
  before a bump.
