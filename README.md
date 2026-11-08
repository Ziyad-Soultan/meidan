# Meidan

A self-hosted workspace for reviewing agent proposals and tracing approved changes back to their request and inputs.

**Status: working, single-owner local prototype.** The application is Elixir + Phoenix LiveView + PostgreSQL. The repository remains private. Meidan is a working name; the open-source license is undecided.

## What works

- A workspace-wide vault with Pages, Skills and Agents; stable references, aliases, backlinks, local maps, text search, revision history and Markdown import/export.
- Useful task detail: accountable member IDs, a separate executor, priority, dates, project-scoped tags, checklist, links, comments and typed mentions. Directory entries do not grant sign-in.
- Shared projects, task boards and a calendar. Tasks without their own date read the project's current launch date.
- A private Git worktree per document draft, with split/inline, unified, and basic rendered-text comparisons.
- Pinned input revisions, stale-input warnings, explicit refresh, human editing, review notes, and inspectable history.
- Server-run checks, digest-bound owner approval, and a separate publication action. Publication updates a workspace document; it does not merge code or deploy anything.
- Revocable propose-only and context-only credentials. A single read-only MCP endpoint exposes published context; the HTTP review interface remains for proposals. Agents cannot approve, publish or directly edit shared records.
- A verified Hermes startup adapter with revision-pinned shared Skills and Agent profiles. Definitions are roles/procedures, not running agents or permission grants.

![The demo board](docs/assets/board.png)

## Run locally

Requires Docker with Compose and OpenSSL. The image builds the Elixir release and browser assets; you do not need Elixir, Node, or Python on the host to run the application.

1. Generate a private installation environment. Existing files are never overwritten:

   ```sh
   sh bin/setup-env "$HOME/.local/share/meidan/local.env"
   ```

2. Build and start the workspace:

   ```sh
   docker compose --env-file "$HOME/.local/share/meidan/local.env" up --build -d
   ```

3. Open http://127.0.0.1:4140 on the Docker host. Sign in with `MEIDAN_OWNER_TOKEN` from that private environment file. Create a project or explicitly load the sample workspace.

The port is published on loopback only. Use an SSH local forward for another computer. Database and workspace state live in separate named volumes; neither is included in Git. Startup applies migrations. Read [operations and security](docs/operations.md) before changing networking, upgrading, or backing up.

Stop without deleting data:

```sh
docker compose --env-file "$HOME/.local/share/meidan/local.env" stop
```

## Try the review workflow

1. Create a project with a launch date, a task with acceptance criteria, and a document mentioning the date.
2. Start a draft from Documents, or let an HTTP client propose one using [the agent interface](docs/agent-api.md).
3. Change the project date in another browser session. Board/calendar references update; the draft becomes stale. Its prose is not silently rewritten.
4. Inspect its pinned original, refresh inputs explicitly, and edit the wording. Run checks, inspect the diff and outcome, then approve.
5. Publish. Open the backward trace and export the resulting document as Markdown.

Checks verify revision consistency, file/proposal agreement, Git whitespace, and the document-only change set. They do **not** prove the wording is correct or that a task is complete. Refreshing inputs alone does not fix stale prose.

## Project demo

The local preview has **Meidan · vault demo**, five illustrative tasks, a shared Meidan index, three Skills, two Agent profiles and an unapproved checked skill proposal. The same index is linked to both demo projects without copying it. The older **Meidan · demo** remains intact, including review/publication changes already made there. Dates and assignments are examples, not commitments. See [the demo walkthrough](docs/demo-workspace.md).

Read [the vault/context contract](docs/vault-and-context.md) and [Hermes setup](clients/hermes/README.md) before configuring a client.

## Verification and scope

See [verification](docs/verification.md) for executed tests and browser evidence. With the documented Elixir/PostgreSQL development environment, run `mix format --check-formatted`, `MIX_ENV=test mix compile --warnings-as-errors`, and `mix test`. The optional [Playwright harness](test/browser/storyboard.py) uses Python as a test client only; the application has no Python runtime dependency.

This is a single-owner prototype, not an enterprise-ready Notion replacement. The read-only MCP endpoint and Hermes startup integration work; teammate authentication, per-project permissions, embeddings, provider execution, general repository diff import and deployment remain out of scope. Markdown rendering uses a limited safe subset and does not fetch external media. Git worktrees are not security sandboxes.

The workspace makes no model calls. An external agent may still send the context it reads to its provider. Self-hosting storage alone does not guarantee local inference or zero network egress.

[Mission](MISSION.md) · [Agent guidelines](AGENTS.md) · [Vocabulary](CONTEXT.md) · [Review contract](docs/review-workflow.md) · [Open questions](docs/open-questions.md) · [Stack decision](docs/adr/0001-local-review-prototype.md)
