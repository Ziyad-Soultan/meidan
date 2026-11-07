# Open questions

## Settled for the local prototype

The first outcome is a document proposal linked to a task and project. Elixir + Phoenix LiveView + PostgreSQL is the approved stack. PostgreSQL owns canonical records and revisions; Markdown exports and Git worktrees are explicit representations. Input/target revision changes block approval and publication. Refresh never silently rewrites prose. Agent access is authenticated HTTP with propose-only authority; model execution is outside this slice.

These decisions are bounded to the prototype. They do not settle the broader product or public release.

## Product validation

- Which real team and cross-agent handoff will use this repeatedly without copying context?
- Does the review-first approach beat adapting an existing self-hosted workspace?
- Which diff representation helps nontechnical reviewers evaluate structured records or repository changes next?

## Review and provenance

- How should partial approval and multiple-document proposals work?
- How should actual provider runs be connected to the current attempt correlation IDs without collecting private reasoning?
- Which kinds of restoration can be supported honestly after publication?

## Storage, integration, and security

- What complete portable export should accompany Markdown, including relationships and history?
- Which MCP clients and credential scopes should be supported first?
- What provides project-level agent isolation, multi-user identity, and secure execution if execution is added?
- What inference/egress configurations must be supported for a fully local installation?

## Release decisions

- Which open-source license fits the intended collaboration and commercial model? Choose before public release or outside contributions.
- Which platforms and upgrade/recovery paths should be supported beyond the tested local Linux Docker setup?
- Is Meidan retained as the public name?

The repository stays private. Broader deployment, licensing, pricing, and release timing remain undecided.
