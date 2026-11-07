# Mission

## Purpose

Make agent-assisted work understandable and controllable by the people responsible for its outcome.

The central experience is review: see the result, understand the difference, intervene when necessary, and follow the evidence backward. Agent throughput is useful only when people can judge what happened and decide what should become shared reality.

## Who it is for

Start by investigating teams whose members use different agents and repeatedly copy context between them. Include reviewers who are not developers. The long-term ambition is a shared team workspace, not a coding dashboard that assumes everyone reads patches.

This is a product hypothesis, not validated demand or a commitment to a particular customer segment.

## Product priorities

1. **Review outcomes clearly.** Show the proposed result alongside the relevant differences. Support the review needs of prose, structured records, and file-based changes without pretending a line diff explains everything.
2. **Trace changes backward.** Connect an outcome to its task, agent run, input revisions, changes, checks, and human decisions. Show missing evidence and failed checks rather than substituting a confident summary.
3. **Keep people in control.** Let people inspect, comment, revise, reject, and approve. Make the effect of approval explicit. Approval, publication, code merge, and deployment are distinct actions.
4. **Keep references consistent.** Shared facts have authoritative records. Views and embedded references point to those records. Derived writing can become stale; it is not silently correct just because a source changed.
5. **Keep ownership and choice with the user.** Aim for self-hosting, portable content, and agent-neutral access. Make data movement and permissions visible. Self-hosted storage alone is not a promise of local inference or zero outbound traffic.

## Worktrees in the product

Use task-attempt drafts for proposed work. A Git worktree is a candidate mechanism for file-based draft changes, not the identity of an agent and not the product's organizing metaphor. A draft may survive an agent handoff. Competing attempts remain separate.

The human-facing language should be draft, preview, changes, review, and publish. Developer details remain inspectable rather than mandatory.

## Boundaries

The initial goal is not full Notion feature parity, another general-purpose IDE, a model provider, or a new agent framework. Execution should be an optional capability connected to the shared workspace. Documents, tasks, and review should remain useful without an agent running.

A shared scratchpad is not automatically trustworthy memory. Distinguish approved decisions, working hypotheses, and temporary notes. Provenance means inspectable artifacts and authorized evidence, not hidden chain-of-thought or indiscriminate storage of private transcripts.

## Current commitment

Ziyad has authorized a first local review prototype. Preserve this direction while implementing the bounded slice described in the implementation plan. Wider product scope, production deployment, and licensing still require a decision.
