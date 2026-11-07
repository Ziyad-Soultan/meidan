# Verification of the first review slice

Executed against the local application on 2026-11-07. The repository remains private. These checks establish a local prototype, not enterprise readiness.

## Automated Elixir checks

The container-local Elixir toolchain and a real PostgreSQL test database returned:

```text
63 tests, 0 failures
```

`mix format --check-formatted` and `mix compile --warnings-as-errors` passed. Prettier checks passed for the application CSS, browser JavaScript, and Compose configuration. No hosted CI workflow has been configured.

Coverage includes immutable record revisions, optimistic conflicts, linked dates, agent/owner permissions, pinned inputs, digest-bound checks/approval, invalidation after edits, stale targets, competing proposals, explicit worktree import, closed drafts, idempotent publication, authenticated comments, full per-draft history beyond 200 events, and live-update/editor protection. Real Git worktrees, path/symlink checks, whitespace failures, unexpected files, and empty-document proposals are exercised rather than mocked.

## Real Chromium storyboard

`test/browser/storyboard.py` passed against both the development server and the packaged production-mode Elixir release. It creates its own non-sensitive project through the actual UI and proposes a document change through the authenticated HTTP interface.

Verified sequence:

1. Create a project, task, and document; submit a proposal using a separate agent credential. Agent approval/publication requests return 403.
2. Change the launch date in another browser session. The board and calendar update; the review shows stale inputs and preserves unsaved human edits.
3. Inspect the original pinned revision, save the human edit, explicitly refresh inputs, and confirm refresh did not rewrite the proposal. Revise the wording and inspect split/unified/rendered outcomes.
4. Run four server checks, add a review note, approve, and publish. Approval and publication are separate UI actions.
5. Read back the exact published document, original project revision, pinned inputs, and eight-event draft trace through HTTP. Download the Markdown export and verify credential revocation.

The resulting document is revision 2, with one publication event. Publication records `git_merged: false` and `deployed: false`. The client is a deterministic HTTP test client, **not an LLM**. This test does not establish a working Codex/Claude/Copilot integration or semantic correctness of arbitrary writing.

No JavaScript page errors or third-party requests were observed in the instrumented primary browser context. Desktop, 900px, and 390px layouts were checked for page-level horizontal overflow. Screenshots were visually inspected. This is not a complete accessibility audit.

![Reviewed proposal](assets/review.png)

![Stale input warning](assets/stale-inputs.png)

## Packaged runtime

The multi-stage Docker build created an Elixir release and fingerprinted browser assets. Compose startup applied migrations to fresh named volumes; both app and PostgreSQL became healthy. `GET /health` returned HTTP 200 with `{"status":"ok"}`. The same browser storyboard passed against that packaged release.

Readback of the running container confirmed UID/GID 1000, a read-only root filesystem, a writable state volume, dropped capabilities, no-new-privileges, and a host binding of **127.0.0.1:4140 only**. PostgreSQL has no published host port. The local runtime environment file is mode 0600.

## Plain copy and project demo

After the UI copy cleanup, 63 ExUnit tests pass. Page headings are Board, Calendar, Documents, Reviews, and Activity; promotional subtitles and empty-state slogans are removed. Useful revision, identity, permission, and stale-input information remains.

The live `Meidan · demo` project contains 14 tasks (5 to do, 2 in progress, 3 in review, 4 done), four documents, and three unapproved proposals. It is explicitly illustrative: dates are not release promises, assignee labels are not user accounts, and proposed tags/mentions are not implemented features. The setup credential was revoked after seeding.

`test/browser/demo_workspace.py` passed against the packaged app without editing the data, running checks, approving, or publishing. It verified populated columns, document content, a checked proposal, an unchecked proposal, a deliberately stale proposal, and desktop/narrow layouts. No page errors or third-party requests were observed in that browser context. The screenshots now show this seeded project; the earlier publication workflow above used its own test project.

## Not verified or implemented

Backup/restore and upgrade rollback have not been drilled. There is no load test, formal security audit, multi-tenant identity, project-level agent permissions, full MCP transport, actual model/provider execution, arbitrary repository execution, deployment engine, or public installation support. Git/filesystem writes are not part of the PostgreSQL transaction. Split comparisons highlight text; inspect the unified Git diff for exact end-of-file newline changes. See [operations](operations.md) for the resulting limits.
