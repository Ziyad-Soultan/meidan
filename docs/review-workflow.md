# Review workflow

Status: product contract. The bounded document-review slice is implemented; broader repository, record-diff, execution, and recovery capabilities remain future work. See [verification](verification.md) for the exercised subset.

Use [the glossary](../CONTEXT.md) for definitions and [the mission](../MISSION.md) for priorities.

## Draft and review lifecycle

1. A person defines a task and its acceptance criteria.
2. An attempt records the relevant input revisions and creates a private draft. File-based work may use a dedicated Git worktree.
3. Contributors make changes and attach evidence. An agent handoff retains the draft's identity; competing attempts remain separate.
4. A reviewer inspects the outcome, differences, affected references, and checks. They can request revisions, edit with an explicit handoff, reject, or approve a specified change set.
5. An authorized publication action applies the approved changes and records the result. Code merge and deployment remain separate unless explicitly included in the approved scope.

A simple task may complete in one attempt. A long-lived agent may contribute to many attempts. Neither an agent name nor a directory path is sufficient to identify the work.

## What a reviewer needs

Show the requested outcome, the starting and proposed states, and a representation suited to the material. Text patches matter, but reviewers may also need rendered before/after previews, field-level differences, relationship changes, or a view of the affected outputs.

Let the reviewer trace a proposed outcome backward through:

- Its task and acceptance criteria.
- The runs and human contributions that produced it.
- Relevant input revisions and source references.
- The actual changes, checks, failures, and missing evidence.
- Approval, publication, and any separately authorized release actions.

An agent's explanation is not proof that a check passed. Evidence must identify what ran and against which revision. Expose uncertainty and unavailable checks.

Record human edits with the same attribution expectations. Coordinate editing or reject stale writes so a resumed agent does not overwrite a reviewer's changes.

## Live references and changing inputs

Authoritative shared facts should update through the same record whether edited on a project page, board, or calendar. Renaming an item should not change its identity.

Derived content and in-progress drafts behave differently. A source edit can make a plan, summary, or draft stale. Show that relationship and require refresh or review where needed; do not silently rewrite reasoning or replace a running attempt's inputs.

Before approval is applied, check that the relevant starting revisions still match. If they do not, show the conflict and require an explicit resolution. An approval for one revision must not silently authorize a different proposal.

## File work and execution boundaries

Assign a worktree to a task attempt's file-based draft, not permanently to an agent. Register its task, repository, base revision, and contributing run. File watching can update observations; it is not the authority for completion or approval.

Worktrees do not provide process, credential, network, or database isolation. Execution isolation is a separate unresolved design. Keep execution optional, and preserve recovery information before cleaning up an abandoned draft. Cleanup must not discard unreviewed work silently.

Shared tasks, calendars, identities, and permissions do not all become Git branches. A change set may connect file changes and record changes without assuming they have the same storage mechanism.

## Approval, publication, and recovery

Before approval, state the exact destination and side effects. Distinguish accepting a document edit, updating a record, merging a branch, and deploying software.

Traceability must reveal a partial publication or failed external action. Do not claim an atomic transaction across Git, a database, and external services unless the eventual design actually provides it. Record retries and recovery without duplicating effects.

A history entry, a reverse patch, and a restoration are different things. Define what can be restored before advertising an undo button, especially when an action has already affected an external system.

## First storyboard

Use non-sensitive test material:

1. A human asks an agent to update a launch page.
2. The agent works in a draft linked to the launch task and the date revision it read.
3. A human changes the launch date through the project page; its board and calendar references reflect the same record.
4. The draft is marked stale. The agent refreshes its proposal, and the reviewer sees the revised page and relevant differences.
5. The reviewer approves the specified page change. Publication and any separate merge or deployment are recorded with their actual outcomes.

This storyboard is authorized for the first local prototype. Its browser test uses a deterministic authenticated HTTP client, not a live model provider. That proves the context/review contract without claiming provider execution or semantic validation of the prose.
