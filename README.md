# Meidan

A self-hosted workspace for reviewing agent proposals and tracing approved changes back to their request and inputs.

**Status: working, single-owner local prototype.** The application is Elixir + Phoenix LiveView + PostgreSQL. The repository remains private. Meidan is a working name; the open-source license is undecided.

## What works

- Shared projects, documents, task boards, and a calendar. Tasks without their own date read the project's current launch date.
- A private Git worktree per document draft, with split/inline, unified, and basic rendered-text comparisons.
- Pinned input revisions, stale-input warnings, explicit refresh, human editing, review notes, and inspectable history.
- Server-run checks, digest-bound owner approval, and a separate publication action. Publication updates a workspace document; it does not merge code or deploy anything.
- Revocable agent credentials and a provider-neutral HTTP interface. Agents can read and propose, but cannot approve, publish, or directly edit shared records.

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

The local development instance includes **Meidan · demo**: 14 tasks, four documents, and three unapproved review scenarios based on this project. Select it in the sidebar. Dates and assignee labels are illustrative, not release commitments or real member accounts. See [the demo walkthrough](docs/demo-workspace.md).

## Verification and scope

See [verification](docs/verification.md) for executed tests and browser evidence. With the documented Elixir/PostgreSQL development environment, run `mix format --check-formatted`, `MIX_ENV=test mix compile --warnings-as-errors`, and `mix test`. The optional [Playwright harness](test/browser/storyboard.py) uses Python as a test client only; the application has no Python runtime dependency.

This is not an enterprise-ready Notion replacement. There is one owner and one workspace, no per-project agent permissions, no MCP transport, no provider execution, no arbitrary repository execution, and no deployment engine. Markdown rendering is deliberately basic and escapes imported HTML. Git worktrees are not security sandboxes.

The workspace makes no model calls. An external agent may still send the context it reads to its provider. Self-hosting storage alone does not guarantee local inference or zero network egress.

[Mission](MISSION.md) · [Agent guidelines](AGENTS.md) · [Vocabulary](CONTEXT.md) · [Review contract](docs/review-workflow.md) · [Open questions](docs/open-questions.md) · [Stack decision](docs/adr/0001-local-review-prototype.md)
