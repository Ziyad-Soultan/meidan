# Agent HTTP interface

The HTTP interface supports the review workflow. The separate read-only [MCP/context interface](vault-and-context.md) exposes published workspace context through one endpoint. No model provider is built in or contacted. Clients own their inference and data-handling policy.

## Credentials and authority

The owner signs in with the installation secret and creates a named connection under **Connect an agent**. Copy the generated token into the client's private credential configuration. Only a SHA-256 digest is stored in PostgreSQL. Revocation prevents subsequent requests. Do not use the owner token in an agent's environment.

Requests use `Authorization: Bearer <agent-token>`. Credential identity is assigned by the server. Supplying an actor in the request cannot impersonate the owner. Names such as "Codex" are owner-chosen connection labels, not verified identities of a model or provider.

A `propose` credential can read the single workspace and contribute to open drafts. A `context` credential authenticates as a read-only reader: it can read canonical records, revisions and context, but not `/api/state`, drafts or activity. It cannot propose, approve, publish or manage credentials. Project-level scoping, ownership isolation, rate limiting and enterprise authentication are not implemented.

| Operation | Agent | Owner |
| --- | --- | --- |
| Read records, revisions, history, drafts, Markdown exports | Yes | Yes |
| Create/edit drafts, refresh inputs, run checks, import artifact, comment | Yes | Yes |
| Create/edit authoritative records | No | Yes |
| Approve, publish, reject | No | Yes |
| Create/list/revoke credentials | No | Yes |

## Read context

Base address on the Docker host: `http://127.0.0.1:4140`. Supply an agent token through a private environment variable, not a committed file.

```sh
curl --fail --silent --show-error -H "Authorization: Bearer $MEIDAN_AGENT_TOKEN" http://127.0.0.1:4140/api/state
```

`GET /api/state` returns `records`, `drafts`, and the most recent 200 workspace events. Task fields include computed `effective_due_date` and `date_source`. Structured relationships remain in `fields.project_id` rather than being copied into every view.

Other reads:

- `GET /api/records/:id`
- `GET /api/records/:id/revisions/:version`
- `GET /api/records/:id/export`
- `GET /api/drafts/:id`
- `GET /api/events?entity_id=:id` returns that entity's complete trace; without the filter, history is capped at 200 events.

The health endpoint is public and returns database readiness, not workspace content.

## Propose a document change

Choose a task and a document linked to its project, or a global shared document. A draft pins the task, project, target and directly linked input revisions. The server creates a real Git branch and worktree for that attempt.

```sh
curl --fail-with-body -H "Authorization: Bearer $MEIDAN_AGENT_TOKEN" -H 'Content-Type: application/json' -d '{"task_id":"TASK_UUID","target_id":"DOCUMENT_UUID","body":"# Proposed title\n\nProposed text.\n"}' http://127.0.0.1:4140/api/drafts
```

Replace the explicitly labelled UUID placeholders before calling. A successful create returns HTTP 201 and the draft's ID and revision. The returned `run_id` is a server-generated correlation identifier for this attempt, not proof that an LLM executed. Meidan does not collect private reasoning or provider transcripts.

`PATCH /api/drafts/:id` takes `{"expected_version": 1, "body": "New proposal\n"}`. Edits invalidate previous checks and approval. An expected revision is a positive JSON integer. A stale revision returns HTTP 409 rather than overwriting another contributor's work.

All mutable draft actions below also take `expected_version`:

| Endpoint | Meaning |
| --- | --- |
| `POST /api/drafts/:id/checks` | Run the four mechanical checks; instruction definitions also receive a Definition metadata check. |
| `POST /api/drafts/:id/refresh` | Pin current input revisions without rewriting the body. |
| `POST /api/drafts/:id/import` | Explicitly import the current managed `document.md`; invalidate checks/approval. |
| `POST /api/drafts/:id/approve` | Owner authorizes the checked, current, exact proposal. |
| `POST /api/drafts/:id/publish` | Owner updates the shared document. Retrying an already published draft is idempotent. |
| `POST /api/drafts/:id/reject` | Owner closes the draft. |

`POST /api/drafts/:id/comments` takes `{"text":"A review note"}` and does not change the proposal revision.

The worktree path is local to the app container. Remote clients should use the HTTP edit endpoint. Sharing those filesystem paths with a process requires a separate trusted arrangement; this prototype does not sandbox or launch that process. Unexpected files block approval/publication.

A changed target document cannot be refreshed away. Start a new draft from the new document revision. A changed input requires explicit refresh and human review of the wording; mechanical checks do not evaluate factual correctness.

## Owner-only operations and errors

- `POST /api/records` takes `kind`, `title`, optional `body`, and `fields`. `kind` is `project`, `task`, `document`, `member`, or `tag`.
- `PATCH /api/records/:id` takes `expected_version` plus changed `title`, `body`, or `fields`. Field maps merge with existing fields.
- `POST /api/tokens` takes `{"name":"Connection label","access":"propose"}` or `access: "context"`; `GET /api/tokens` lists public credential metadata; `DELETE /api/tokens/:id` revokes it.

Projects have `launch_date`. Tasks additionally support priority, member responsibility, executor, checklist, tag IDs and links. Documents support collection, folder, aliases and multiple `project_ids`; the legacy `project_id` remains readable. Members have a unique handle; tags belong to one project. See the vault/context contract and `Meidan.RecordFields` for validated field shapes. Task status is `open`, `in_progress`, `review`, or `done`. Dates use `YYYY-MM-DD`; absent task dates inherit the project date. Text bodies are UTF-8 with a 100,000-byte limit.

Context HTTP reads are `GET /api/context/bootstrap`, `/catalog`, `/search`, and `/pages/:id`. Catalog/search expose explicit `offset` and `limit`. Page reads accept `version`, `offset` and `limit`; instruction reads require an explicit revision. The context manifest excludes drafts. Context-only `GET /api/records/:id` uses the same bounded record reader and requires `?version=N` for instruction definitions. `/api/records/:id/revisions/:version` is already revision-pinned. Unversioned file export is not available to context-only credentials.

Controlled errors use `{"error":{"code":"...","message":"..."}}`. Authentication failures return 401; forbidden operations 403; missing/malformed identifiers 404; stale/conflicting/closed review state 409; invalid input 422. Browser owner actions also require a signed session and CSRF protection. Host/origin violations are rejected before these actions.
