# Agent HTTP interface

This slice provides authenticated HTTP, not MCP. Use a tool capable of making HTTP requests; no model provider is built in or contacted. Run the agent wherever you choose. The client is responsible for its own inference and data-handling policy.

## Credentials and authority

The owner signs in with the installation secret and creates a named connection under **Connect an agent**. Copy the generated token into the client's private credential configuration. Only a SHA-256 digest is stored in PostgreSQL. Revocation prevents subsequent requests. Do not use the owner token in an agent's environment.

Requests use `Authorization: Bearer <agent-token>`. Credential identity is assigned by the server. Supplying an actor in the request cannot impersonate the owner. Names such as "Codex" are owner-chosen connection labels, not verified identities of a model or provider.

Every valid agent can read the entire single workspace and can contribute to any open draft. Project-level scoping, ownership isolation between agents, rate limiting, and enterprise authentication are not implemented.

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

Choose a task and document in the same project. A draft pins the task and project revisions and the document's base revision. The server creates a real Git branch and worktree for that attempt.

```sh
curl --fail-with-body -H "Authorization: Bearer $MEIDAN_AGENT_TOKEN" -H 'Content-Type: application/json' -d '{"task_id":"TASK_UUID","target_id":"DOCUMENT_UUID","body":"# Proposed title\n\nProposed text.\n"}' http://127.0.0.1:4140/api/drafts
```

Replace the explicitly labelled UUID placeholders before calling. A successful create returns HTTP 201 and the draft's ID and revision. The returned `run_id` is a server-generated correlation identifier for this attempt, not proof that an LLM executed. Meidan does not collect private reasoning or provider transcripts.

`PATCH /api/drafts/:id` takes `{"expected_version": 1, "body": "New proposal\n"}`. Edits invalidate previous checks and approval. An expected revision is a positive JSON integer. A stale revision returns HTTP 409 rather than overwriting another contributor's work.

All mutable draft actions below also take `expected_version`:

| Endpoint | Meaning |
| --- | --- |
| `POST /api/drafts/:id/checks` | Run the four server checks against this proposal. |
| `POST /api/drafts/:id/refresh` | Pin current input revisions without rewriting the body. |
| `POST /api/drafts/:id/import` | Explicitly import the current managed `document.md`; invalidate checks/approval. |
| `POST /api/drafts/:id/approve` | Owner authorizes the checked, current, exact proposal. |
| `POST /api/drafts/:id/publish` | Owner updates the shared document. Retrying an already published draft is idempotent. |
| `POST /api/drafts/:id/reject` | Owner closes the draft. |

`POST /api/drafts/:id/comments` takes `{"text":"A review note"}` and does not change the proposal revision.

The worktree path is local to the app container. Remote clients should use the HTTP edit endpoint. Sharing those filesystem paths with a process requires a separate trusted arrangement; this prototype does not sandbox or launch that process. Unexpected files block approval/publication.

A changed target document cannot be refreshed away. Start a new draft from the new document revision. A changed input requires explicit refresh and human review of the wording; mechanical checks do not evaluate factual correctness.

## Owner-only operations and errors

- `POST /api/records` takes `kind`, `title`, optional `body`, and `fields`. `kind` is `project`, `task`, or `document`.
- `PATCH /api/records/:id` takes `expected_version` plus changed `title`, `body`, or `fields`. Field maps merge with existing fields.
- `POST /api/tokens` takes `{"name":"Connection label"}`; `GET /api/tokens` lists public credential metadata; `DELETE /api/tokens/:id` revokes it.

Record fields are deliberately small: projects have `launch_date`; tasks have `project_id`, `status`, `owner`, `due_date`, and `acceptance`; documents have `project_id`. Task status is `open`, `in_progress`, `review`, or `done`. Dates use `YYYY-MM-DD`. Empty/absent task dates inherit the project date. Text bodies are UTF-8 with a 100,000-byte limit.

Controlled errors use `{"error":{"code":"...","message":"..."}}`. Authentication failures return 401; forbidden operations 403; missing/malformed identifiers 404; stale/conflicting/closed review state 409; invalid input 422. Browser owner actions also require a signed session and CSRF protection. Host/origin violations are rejected before these actions.
