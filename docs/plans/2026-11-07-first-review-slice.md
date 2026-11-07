# First review slice implementation plan

**Goal:** Run a real Phoenix LiveView launch-date storyboard backed by PostgreSQL, with versioned records, task-specific Git worktrees, diffs, stale-input checks, approval, publication, and a backward trace.

**Authorization:** Ziyad explicitly selected Elixir + Phoenix LiveView + PostgreSQL and approved the container-local tooling installation. The archived Python implementation is preserved outside the repository and is not part of the product.

**Architecture:** A Workspace context owns records, immutable revisions, drafts, evidence, approval, and audit events. PostgreSQL transactions and a workspace-wide advisory transaction lock enforce revision rules. Phoenix PubSub updates LiveViews; it does not replace durable storage. A managed Worktrees module operates only on app-owned draft artifacts. Publication changes a workspace document, not a repository main branch or a deployment.

**Stack:** Elixir, Phoenix LiveView, Ecto/PostgreSQL, Git, local CSS and bundled LiveView JavaScript. An authenticated HTTP interface lets agents read context and propose changes without being allowed to approve themselves. No model calls or arbitrary agent execution.

## 1. Framework and configuration

Generate the standard Phoenix scaffold, configure database URLs through environment variables, and keep runtime state and credentials outside Git. Use a dedicated PostgreSQL container and databases. Confirm the baseline framework tests against real PostgreSQL.

## 2. Workspace contract, test first

Create `test/meidan/workspace_test.exs` before `lib/meidan/workspace.ex`. Write failing tests for record creation, immutable revisions, optimistic update conflicts, real project references, and persistence. Extend with pinned draft context, stale approval rejection, explicit refresh, digest-bound checks and approval, invalidation after edits, and idempotent publication. Run each group RED then GREEN against the actual database.

## 3. Task worktrees, test first

Create `test/meidan/worktrees_test.exs` before `lib/meidan/worktrees.ex`. Test real branches and worktrees, competing attempts, external file edits, path/symlink rejection, unexpected files, and real Git whitespace checks. Keep all artifacts under the configured app-owned data directory. Add explicit import and stale-file publication tests to the Workspace contract.

## 4. Authentication and agent HTTP interface

Create controller and authentication tests before implementation. The browser owner signs in using an installation secret; agents use revocable hashed bearer tokens. Enforce roles server-side, bind actor attribution to credentials, reject lost updates, and deny agent approval/publication. Keep the prototype loopback-only by default and protect browser actions with normal Phoenix CSRF/session/origin controls.

## 5. LiveView UI, test first

Create `test/meidan_web/live/workspace_live_test.exs` before the workspace LiveView. Implement project/date editing, task board/calendar projections, document viewing, draft editing, split/unified/rendered review, pinned-source inspection, evidence and comments, explicit approval/publication, and an activity trace. Test PubSub updates without overwriting an in-progress editor. All imported text is escaped or safely rendered.

## 6. Exercise the actual browser

Run the app and use a real Chromium browser to create a draft, edit its input date from another session, observe the stale warning and updated board/calendar, refresh explicitly, edit the proposal, run checks, approve, and publish. Verify resulting database revisions, history, and absence of Git merge/deployment. Inspect the UI screenshot and browser errors.

## 7. Deliver

Run ExUnit, format/compile checks, production asset build, and Docker startup verification. Update README, supported-scope notes, agent guidelines, and the project brief. Commit only source/tests/docs/lockfiles, verify private GitHub readback, and deliver the same commit to the clean Samba project without changing share policy.

## Limits

This slice is a single-owner local prototype, not enterprise authentication or a sandbox against processes running as the same OS user. No arbitrary repository editing, provider execution, automatic merges, deployments, public publishing, or license selection is authorized. An HTTP agent integration is in scope; a full MCP transport and production multi-tenancy can follow after the review contract is proven.
