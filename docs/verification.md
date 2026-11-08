# Verification

Executed against the packaged local preview on 2026-11-08. This is a single-owner prototype. No hosted CI workflow or enterprise-readiness claim is included.

## Automated checks

- `mix format --check-formatted`
- `MIX_ENV=test mix compile --warnings-as-errors`
- `mix test`: 110 tests, 0 failures
- Pure Hermes adapter boundary tests: 7 tests, 0 failures

The Elixir tests use a separate real PostgreSQL test database. Coverage includes immutable revisions, optimistic conflicts, canonical references, tag/member identity, metadata validation, context-only access, published revision reads, pagination, safe rendering, stale input/target protection, managed Git worktrees, review/publication and LiveView editing. Regression cases cover resolved/missing links and pending task-link input during unrelated workspace updates.

## Actual Hermes startup

`test/clients/live_context.py` used the installed Hermes runtime, its native MCP discovery, the real plugin API and real `AIAgent` startup in an isolated context-local home. It discovered the five Meidan tools and loaded three shared Skills and two Agent profiles.

After an owner-authorized revision of the marked demo builder profile, the existing agent's system prompt stayed byte-identical. A new agent received the published update, and the old exact revision remained readable. No model was called. The user's live profile was not reconfigured. Test credentials were revoked and subsequent reads returned 401.

The adapter respects the runtime's 4,000-character section limit. It rejects failed, malformed, truncated or oversized startup context rather than silently loading part of a definition.

## MCP transport

A real Python MCP SDK 2.3.0 client negotiated protocol `2025-03-26`, discovered five read-only tools, completed 12 sequential bootstrap calls and eight concurrent canonical reads. The test credential was revoked and read back as revoked.

The server uses POST request/response and session DELETE. GET push streaming returns 405. This deliberately avoids the observed SDK race that routed a request's response onto a GET stream while returning 202 to its POST. No server-push capability is claimed.

## Real Chromium

Three scripts exercise the packaged release:

1. `test/browser/storyboard.py` creates its own project and performs the date-change, stale-input, preserved-human-edit, diff, checks, approval and separate publication sequence. HTTP readback verified published revision 2, an eight-event trace, credential revocation, and `git_merged: false`, `deployed: false`. This is a deterministic HTTP proposal client, not an LLM.
2. `test/browser/demo_workspace.py` inspects the existing 14-task project without modifying it. It respects current draft/publication state instead of assuming the original seed is unchanged. The original four documents remain; the shared index appears as a fifth linked document.
3. `test/browser/vault_workspace.py` verifies the Skills/Agents collections, index, local map focus, actual editor publication, stable-ID rename, aliases, backlinks, conflict preservation, task fields/links/checklist/mentions, and ZIP export. Its skill proposal remains unapproved. It writes only marked verification pages and the separate vault-demo task.

No page errors or third-party browser requests were observed in these instrumented contexts. The vault/task/map checks cover 1600px, 900px and 390px widths. A computed-style regression prevents narrow sidebar labels from stacking into single letters. Screenshots were visually inspected; this is not a complete accessibility audit.

![Vault index](assets/vault.png)

![Local connections](assets/vault-map.png)

![Shared skill review](assets/skill-review.png)

## Persistence and runtime

The packaged build compiled the release and fingerprinted assets. `/health` returned HTTP 200 with `{"status":"ok"}`. The app is unprivileged, has a read-only root filesystem, and retains a writable state volume. The host binding remains `127.0.0.1:4140`; PostgreSQL has no published host port.

A pre-upgrade backup and a fresh paired PostgreSQL/runtime backup were taken outside source in private directories. Dump/archive modes are 0600 and directory mode is 0700. `pg_restore --list` accepted the dump. The final preview replacement preserved all 63 records and eight review drafts present at that checkpoint byte-for-byte in authenticated state readback. Later verification added explicitly marked test data and demo revisions. A rollback image was retained.

## Limits of this evidence

Backup creation and package replacement were exercised; a full restore, disaster recovery and schema rollback were not drilled. There is no load benchmark or formal security audit. Multi-user/tenant authorization, arbitrary repository execution, provider execution and a general code-diff importer remain absent. Worktree/filesystem writes are not part of a PostgreSQL transaction. See [operations](operations.md) and [the vault/context contract](vault-and-context.md).
