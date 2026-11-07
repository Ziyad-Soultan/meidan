# Approved Phoenix review prototype

Status: accepted for the first slice.

Ziyad selected Elixir + Phoenix LiveView + PostgreSQL. Use one Phoenix application rather than Python or an immediate Rust helper. The main product is a collaborative review workspace, not an execution engine.

PostgreSQL is authoritative for structured records, documents, revisions, and the review lifecycle. Markdown export and managed draft files are explicit representations, not competing live sources of truth. This favors transactional review over direct editing of a shared Markdown vault; revisit portable storage before broader adoption.

Use Phoenix PubSub for live invalidation and refresh. Use database transactions and a workspace-wide PostgreSQL advisory transaction lock for concurrency and approvals in this single-workspace slice. Passing messages between LiveViews is not a consistency guarantee.

A managed Git module creates a worktree per task attempt for the document artifact. Import external file edits explicitly. Publishing a document does not merge its branch or deploy code. Untrusted process execution and multi-user enterprise identity are outside this slice.

The original uncommitted Python prototype was archived outside the repository before the switch. The repository remains private and the open-source license remains undecided.
