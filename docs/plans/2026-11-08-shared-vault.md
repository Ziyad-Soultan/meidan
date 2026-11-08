# Shared vault and agent context implementation plan

> For Hermes: execute this checkpoint directly with test-driven development. No delegation was requested.

## Goal and approved scope

Build a workspace-wide vault below Projects, useful task details and links, stable directory/tag identities, and shared skill/agent definitions. Prove read-only context discovery and session bootstrap with Hermes first. Keep the existing owner-only sign-in, agent-proposes/owner-publishes review policy, private repository, and local-only preview.

The submitted choices were a shared workspace vault; member records with stable IDs while retaining owner-only sign-in; and vault/tasks before general code reviews. The subsequent addition is a shared Skills and Agents catalog with Hermes as the first integration proof.

Out of scope: embeddings, provider execution, corporate repository access, patch import, teammate authentication, per-project security, live Obsidian/filesystem synchronization, notifications, binary attachments, and an open-source release.

## Architecture

PostgreSQL and immutable record revisions remain authoritative. Existing project documents also appear in the shared vault without copying or changing their IDs. A document has a collection (pages, skills, agents) and may reference multiple projects. Managed folder paths are organization/export hints, never identity. Existing legacy project_id links remain valid.

Members and project tags are identifiable records, not free-text substitutes for authentication. Tasks retain their existing fields and gain ID-backed responsibility, priority, checklist, and typed links. Agent profiles describe roles and reference skills; they are neither agent credentials nor processes.

The Vault module owns page queries, safe Markdown links/backlinks, graph/search, instruction metadata and versioned context manifests. The Workspace module remains the sole canonical write/revision/review policy. Browser, authenticated context reads, MCP and the Hermes adapter use the same record identities. No transport can approve or publish on an agent's behalf.

## Checkpoint 1: contracts and RED tests

Files: CONTEXT.md; this plan; test/meidan/vault_test.exs.

1. Add glossary terms for vault pages, skill, agent profile, member, tag, task link and context manifest. No implementation instructions in the glossary.
2. Write behavior tests for global pages, shared project references, stable link/backlink identities, instruction validation, member/tag validation, task links and unapproved skill proposals.
3. Run the new tests in the existing Docker development toolchain against the dedicated _test database. Confirm failures are missing features, not a broken harness.

Example contract:

    {:ok, page} = Workspace.create_record(%{"kind" => "document", "title" => "Guide"}, owner)
    assert page.fields["project_id"] == nil
    assert Vault.page!(page.id).id == page.id

## Checkpoint 2: canonical records and vault behavior

Files: lib/meidan/workspace.ex; lib/meidan/vault.ex; lib/meidan/vault/markdown.ex; priv/repo/migrations/20261108053000_shared_vault.exs; mix.exs.

1. Extend the record kind constraint additively for member/tag records; add scoped tag and handle uniqueness constraints and a search index. Never rewrite historical revisions or demo documents.
2. Validate document collections and project references; skill/profile frontmatter; task member/executor IDs; same-project tag IDs; bounded checklist and link values. Reject unsafe URLs and missing internal targets.
3. Extend draft eligibility to global/reused pages. Pin directly linked canonical page revisions and keep target revisions protected. Add instruction-format checks without changing existing ordinary-document check semantics.
4. Implement plain text search, metadata queries, ID-based links, backlinks, broken-link visibility, graph neighborhoods, raw Markdown and portable bundle export. Parse Markdown links outside code blocks; never execute imported content or load remote images.
5. Run new tests and the complete existing suite. Fix regressions before adding UI.

## Checkpoint 3: browser workflows

Files: lib/meidan_web/live/workspace_live.*; lib/meidan_web/live/vault_live.*; lib/meidan_web/live/task_live.*; lib/meidan_web/components/workspace_components.ex; priv/static/assets/css/app.css; lib/meidan_web/router.ex; LiveView tests.

1. Add Vault navigation below Projects, with Pages, Skills, Agents and Map. Keep plain headings and the existing visual language.
2. Implement page creation/editing, project links, safe Markdown display, import/export, search and backlinks. Preserve unsaved edits on background updates and reject stale writes.
3. Open a task's detail view from its card. Edit description, acceptance, dates, priority, member owner and separate executor. Manage project tags, checklist and explicit internal/external Links.
4. Add directory-backed mentions to task comments, with stored member IDs and no promise of notification delivery. Clearly distinguish directory membership from sign-in.
5. Test create/link/rename/backlink, filtering, cross-project reuse, task edits and authorization in LiveView, then in Chromium at desktop/mobile sizes.

## Checkpoint 4: agent access and Hermes proof

Files: context controller/transport modules; clients/hermes; agent access tests; docs/agent-context.md.

1. Add a bounded read-only MCP catalog/read/search/bootstrap interface and matching authenticated context reads. Preserve host/origin/auth checks and existing revocation semantics. Use an MCP library if it fits the existing application; verify real protocol behavior with the Python SDK test client.
2. Add a context-only credential mode so the demo integration cannot use the propose endpoints. Keep tokens outside source and never use the installation credential as an agent credential.
3. Implement the Hermes adapter using documented plugin/system-prompt registration. Session startup loads a small manifest, then approved full definitions are read on demand. Cache by session and revision; do not mutate an ongoing session's past prompt.
4. Exercise real Hermes startup discovery and the registered context section without making a model call. Distinguish protocol, plugin, automatic discovery and model-driven skill activation evidence. Do not claim compatibility with untested clients.
5. Do not edit AGENTS.md or modify another Hermes profile. Do not reload the active conversation's toolset or force a gateway restart.

## Checkpoint 5: populated demo and delivery

Files: demo fixture/seed helper; test/browser/vault_workspace.py; docs/demo-workspace.md; docs/verification.md; README.md; project briefs.

1. Add a separate Meidan · vault demo with illustrative pages, skills, role profiles, members, tags and task links. Reuse the shared index from both demo projects. Preserve existing projects, task titles, documents, and unapproved review examples; do not reseed over user edits.
2. Back up the live database/workspace before migrations or release replacement. Build the packaged image and replace only the existing Meidan preview service, leaving loopback binding and volumes intact.
3. Run formatter, warnings-as-errors compilation, all ExUnit tests, browser regression, vault interactions, negative authorization checks, MCP and Hermes discovery proof. Inspect screenshots and reject layout overflow or script execution.
4. Record exact evidence and unsupported features. Review staged diff and secrets exclusion. Commit and deliver only to the existing private GitHub repository and Samba project mirror, then verify both exact revisions/content.
5. Mirror the concise project brief in Astro Inbox and Obsidian. Report the preview URL and one concrete demo entry point, not a claim of enterprise readiness.
