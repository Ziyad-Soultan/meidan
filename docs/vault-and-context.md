# Shared vault and agent context

## Storage and identity

The workspace has one vault, not a vault per project. Pages, Skills and Agents are collections of the same versioned Markdown record. A page can have no project or be linked to several projects without being copied.

PostgreSQL owns current records and immutable revision snapshots. The page UUID is its identity. Titles, folder labels and aliases can change. Aliases are searchable names, not alternate IDs. Folder labels do not create a separate filesystem or security boundary.

Use `[label](meidan://pages/PAGE_UUID)` for an internal page link. Replace the labelled placeholder with a real ID from the page's Reference field. Backlinks and maps resolve IDs. Renaming a target keeps references intact; authored link labels and prose are not silently rewritten. Heading anchors are display/navigation aids, not a replacement for record IDs.

Search uses PostgreSQL full-text search plus literal title/body/alias matching. Maps show explicit page, task and project links, default to a local page view, and offer a focus selector. The all-record view is capped at 80 nodes and reports truncation. There is no embedding index or semantic inference of relationships.

## Skills and agent profiles

A Skill has Markdown instructions and YAML `name` and `description` frontmatter. Names use lowercase words separated by hyphens and are unique within the collection. Definition headers are limited to 8 KB. YAML anchors, aliases and tags are unsupported.

An Agent profile is a shared role definition. Its optional YAML `skills` list contains existing shared Skill UUIDs. This is Meidan's provider-neutral profile schema, not a claim that every provider accepts the file as a native agent configuration. Profiles do not start processes, authenticate clients, switch models or grant host permissions.

Only current published definitions appear in the catalog. Full reads accept exact published revisions. Owner page edits explicitly publish a new revision. Agent proposals stay in the existing review flow; skill/profile proposals also need the server's Definition metadata check before approval and separate publication.

Markdown import accepts one file at a time. Raw page export preserves its body. Vault ZIP export has a manifest of IDs, revisions, source digests and paths, with resolvable internal Markdown destinations rewritten to relative files:

- `pages/UUID.md`
- `skills/name/SKILL.md`
- `agents/name.md`

This is a portable content export, not live Obsidian sync or a database backup. Script bundles, attachments and arbitrary filesystem ingestion are not implemented.

## Tasks and people

Task detail supports description, acceptance criteria, status, priority, date, an accountable member, a separate member/connection executor, checklist, project tags, explicit links and comments. Empty task dates inherit the project date. Pending checklist/link changes require Save task. Typed links may point to Meidan records or HTTP(S) bookmarks; the UI's internal picker lists vault pages. External links are not fetched.

Member records have stable IDs and unique handles. They are directory entries, not authenticated teammate accounts. Comments can reference member IDs and display mention chips; notifications are not implemented. Tags have stable IDs and names unique within one project. Identical names in different projects remain different tags.

## One MCP connection

The authenticated endpoint is `/mcp`. It exposes five read-only tools:

| Tool | Purpose |
| --- | --- |
| `context_bootstrap` | Published catalog, optionally with a selected profile. |
| `vault_catalog` | Paginated Skill/Agent metadata with IDs and revisions. |
| `vault_search` | Paginated published page text search. |
| `vault_read` | Published page/definition read, with character pagination. Skills/profiles require an explicit revision. |
| `record_read` | Canonical task, project, member, tag or page by ID and optional revision. Instruction definitions still require a revision. |

A context-only credential reads canonical records and published context. It cannot read `/api/state`, drafts or activity, propose changes, manage credentials, approve or publish. Existing propose credentials retain the HTTP review interface. All credentials still have workspace-wide scope; project associations are not authorization rules.

MCP makes the catalog reachable; automatic loading is a client responsibility. The first verified adapter is Hermes. It adds bounded catalog metadata and an optional profile at a new session boundary, loads procedures on demand, and leaves an existing session's prompt unchanged after a publication. See [Hermes setup](../clients/hermes/README.md). Claude Code, Codex and Copilot were not exercised.

The MCP server uses POST request/response communication and session DELETE. It deliberately returns 405 for GET push streaming. MCP permits this mode; a request must receive its response on its POST rather than being answered with 202 on an unrelated GET stream.[3] This avoids the observed SDK GET-stream routing race. The live transport test included repeated and concurrent reads.

## Deliberate limits

One owner signs in. There is no teammate sign-in, SSO, tenant or per-project authorization, arbitrary agent execution, repository-provider connection, general code-diff importer or deployment engine. Existing reviews show managed task-attempt Markdown Git diffs, not arbitrary corporate repository changes.

Meidan does not call a model provider. An external client may send retrieved context to its own provider. Company-local storage does not enforce local inference or network-egress policy.

## Sources

[3] https://modelcontextprotocol.io/specification/2025-03-26/basic/transports
