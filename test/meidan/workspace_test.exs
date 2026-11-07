defmodule Meidan.WorkspaceTest do
  use Meidan.DataCase, async: false
  alias Meidan.Workspace
  @owner %{id: "owner", name: "You", role: "owner"}
  @agent %{id: "agent-a", name: "Claude Code", role: "agent"}

  setup do
    old = Application.fetch_env!(:meidan, :data_dir)
    dir = Path.join(System.tmp_dir!(), "meidan-workspace-#{Ecto.UUID.generate()}")
    Application.put_env(:meidan, :data_dir, dir)

    on_exit(fn ->
      Application.put_env(:meidan, :data_dir, old)
      File.rm_rf!(dir)
    end)

    :ok
  end

  defp workspace do
    {:ok, project} =
      Workspace.create_record(
        %{"kind" => "project", "title" => "Launch", "fields" => %{"launch_date" => "2026-12-01"}},
        @owner
      )

    {:ok, task} =
      Workspace.create_record(
        %{
          "kind" => "task",
          "title" => "Update launch page",
          "fields" => %{
            "project_id" => project.id,
            "status" => "in_progress",
            "acceptance" => "Use the current launch date"
          }
        },
        @owner
      )

    {:ok, doc} =
      Workspace.create_record(
        %{
          "kind" => "document",
          "title" => "Launch page",
          "body" => "# Launch\n\nDecember 1.\n",
          "fields" => %{"project_id" => project.id}
        },
        @owner
      )

    %{project: project, task: task, doc: doc}
  end

  defp draft_workspace do
    data = workspace()

    {:ok, draft} =
      Workspace.create_draft(
        data.task.id,
        data.doc.id,
        "# Launch\n\nDecember 1. Join us.\n",
        @agent
      )

    Map.put(data, :draft, draft)
  end

  defp ready(draft) do
    {:ok, checked} = Workspace.run_checks(draft.id, draft.version, @agent)
    {:ok, approved} = Workspace.approve(draft.id, checked.version, @owner)
    approved
  end

  test "records keep immutable revision snapshots" do
    %{project: project} = workspace()

    assert {:ok, updated} =
             Workspace.update_record(
               project.id,
               1,
               %{"fields" => %{"launch_date" => "2026-12-08"}},
               @owner
             )

    assert updated.version == 2
    assert Workspace.record!(project.id).fields["launch_date"] == "2026-12-08"
    assert Workspace.revision!(project.id, 1)["fields"]["launch_date"] == "2026-12-01"
  end

  test "an old record revision cannot overwrite a newer edit" do
    %{project: project} = workspace()
    assert {:ok, _} = Workspace.update_record(project.id, 1, %{"title" => "New title"}, @owner)

    assert {:error, %{code: :conflict}} =
             Workspace.update_record(project.id, 1, %{"title" => "Lost update"}, @owner)

    assert Workspace.record!(project.id).title == "New title"
  end

  test "board and calendar dates are live references rather than copied fields" do
    %{project: project, task: task} = workspace()

    Workspace.update_record(
      project.id,
      1,
      %{"fields" => %{"launch_date" => "2026-12-08"}},
      @owner
    )

    projected = Enum.find(Workspace.snapshot().records, &(&1.id == task.id))
    assert projected.effective_due_date == "2026-12-08"
    assert projected.date_source == project.id
    refute Map.has_key?(Workspace.record!(task.id).fields, "due_date")
  end

  test "a cleared task date falls back to its linked project date" do
    %{project: project, task: task} = workspace()

    assert {:ok, _} =
             Workspace.update_record(task.id, 1, %{"fields" => %{"due_date" => ""}}, @owner)

    projected = Enum.find(Workspace.snapshot().records, &(&1.id == task.id))
    assert projected.effective_due_date == project.fields["launch_date"]
    assert projected.date_source == project.id
  end

  test "a draft retains its complete trace beyond the workspace activity limit" do
    %{draft: draft} = draft_workspace()

    for i <- 1..201,
        do: assert({:ok, _} = Workspace.comment(draft.id, "Review note #{i}", @owner))

    events = Workspace.history(draft.id)
    assert length(events) == 202
    assert hd(events).kind == "draft.created"
    assert List.last(events).details["text"] == "Review note 201"
    assert length(Workspace.history()) == 200
  end

  test "unknown fields and malformed dates are rejected" do
    assert {:error, %{code: :invalid}} =
             Workspace.create_record(
               %{
                 "kind" => "project",
                 "title" => "Bad",
                 "fields" => %{"launch_date" => "tomorrow"}
               },
               @owner
             )

    assert {:error, %{code: :invalid}} =
             Workspace.create_record(
               %{"kind" => "project", "title" => "Bad", "fields" => %{"unknown" => true}},
               @owner
             )
  end

  test "project references must identify an actual project" do
    %{doc: doc} = workspace()

    assert {:error, %{code: :invalid}} =
             Workspace.create_record(
               %{
                 "kind" => "task",
                 "title" => "Wrong parent",
                 "fields" => %{"project_id" => doc.id}
               },
               @owner
             )
  end

  test "agents propose changes rather than directly editing canonical records" do
    %{project: project} = workspace()

    assert {:error, %{code: :forbidden}} =
             Workspace.update_record(project.id, 1, %{"title" => "Agent overwrite"}, @agent)

    assert {:error, %{code: :forbidden}} =
             Workspace.create_record(%{"kind" => "project", "title" => "Agent project"}, @agent)
  end

  test "a draft pins its input revisions and has a real task-specific worktree" do
    %{project: project, task: task, doc: doc, draft: draft} = draft_workspace()
    assert draft.base_version == doc.version
    assert draft.context[project.id]["version"] == 1
    assert draft.context[task.id]["version"] == 1
    assert File.read!(Path.join(draft.worktree["path"], "document.md")) == draft.body
    assert draft.run_id
    assert Workspace.record!(doc.id).body == doc.body
  end

  test "review exposes the original request, meaningful differences, and attribution" do
    %{task: task, draft: draft} = draft_workspace()
    review = Workspace.review!(draft.id)
    assert review.task.id == task.id
    assert review.artifact["unified"] =~ "+December 1. Join us."
    assert Enum.any?(review.rows, &(&1.kind == "replace"))
    assert hd(review.events).actor["id"] == @agent.id
    assert draft.checks == []
  end

  test "a changed input marks a draft stale and prevents approval" do
    %{project: project, draft: draft} = draft_workspace()

    Workspace.update_record(
      project.id,
      1,
      %{"fields" => %{"launch_date" => "2026-12-08"}},
      @owner
    )

    assert [%{"id" => id}] = Workspace.review!(draft.id).stale_inputs
    assert id == project.id
    assert {:error, %{code: :stale_inputs}} = Workspace.approve(draft.id, 1, @owner)
  end

  test "refreshing inputs is explicit and does not rewrite a proposal" do
    %{project: project, draft: draft} = draft_workspace()

    Workspace.update_record(
      project.id,
      1,
      %{"fields" => %{"launch_date" => "2026-12-08"}},
      @owner
    )

    assert {:ok, refreshed} = Workspace.refresh(draft.id, 1, @agent)
    assert refreshed.body == draft.body
    assert refreshed.context[project.id]["version"] == 2
    assert Workspace.review!(draft.id).stale_inputs == []
  end

  test "refresh cannot hide a newer target document revision" do
    %{doc: doc, draft: draft} = draft_workspace()
    Workspace.update_record(doc.id, 1, %{"body" => "Human's newer document"}, @owner)
    assert {:error, %{code: :target_changed}} = Workspace.refresh(draft.id, 1, @agent)
  end

  test "approval requires actual server checks for the exact proposal" do
    %{draft: draft} = draft_workspace()
    assert {:error, %{code: :checks_required}} = Workspace.approve(draft.id, 1, @owner)
    assert {:ok, checked} = Workspace.run_checks(draft.id, 1, @agent)
    assert length(checked.checks) == 4

    assert Enum.all?(
             checked.checks,
             &(&1["passed"] and &1["source"] == "server" and &1["digest"] == checked.digest)
           )

    assert {:ok, approved} = Workspace.approve(draft.id, checked.version, @owner)
    assert approved.approval["digest"] == approved.digest
  end

  test "agents cannot approve or publish their own proposals" do
    %{draft: draft} = draft_workspace()
    approved = ready(draft)
    assert {:error, %{code: :forbidden}} = Workspace.approve(draft.id, approved.version, @agent)
    assert {:error, %{code: :forbidden}} = Workspace.publish(draft.id, approved.version, @agent)
  end

  test "editing an approved proposal invalidates checks and approval" do
    %{draft: draft} = draft_workspace()
    approved = ready(draft)

    assert {:ok, edited} =
             Workspace.update_draft(draft.id, approved.version, "Changed proposal\n", @owner)

    assert edited.status == "draft"
    assert edited.approval == nil
    assert edited.checks == []
    refute edited.digest == approved.digest
  end

  test "external worktree edits block publication until explicitly imported and reviewed" do
    %{draft: draft} = draft_workspace()
    approved = ready(draft)
    File.write!(Path.join(draft.worktree["path"], "document.md"), "External edit\n")
    assert Workspace.review!(draft.id).out_of_sync

    assert {:error, %{code: :worktree_changed}} =
             Workspace.publish(draft.id, approved.version, @owner)

    assert {:ok, imported} = Workspace.import_worktree(draft.id, approved.version, @agent)
    assert imported.body == "External edit\n"
    assert imported.approval == nil
    assert imported.checks == []

    assert List.last(Workspace.history(draft.id)).details["file_author"] ==
             "unattributed external edit"
  end

  test "publication updates the document exactly once without merging or deploying" do
    %{doc: doc, draft: draft} = draft_workspace()
    approved = ready(draft)
    assert {:ok, published} = Workspace.publish(draft.id, approved.version, @owner)
    assert {:ok, retry} = Workspace.publish(draft.id, approved.version, @owner)
    assert published.status == retry.status and published.status == "published"
    assert Workspace.record!(doc.id).body == draft.body
    assert Workspace.record!(doc.id).version == 2
    events = Enum.filter(Workspace.history(draft.id), &(&1.kind == "draft.published"))
    assert length(events) == 1
    assert hd(events).details["approval"]["digest"] == draft.digest
    assert hd(events).details["git_merged"] == false
    assert hd(events).details["deployed"] == false
  end

  test "publication rejects inputs that changed after approval" do
    %{project: project, draft: draft, doc: doc} = draft_workspace()
    approved = ready(draft)

    Workspace.update_record(
      project.id,
      1,
      %{"fields" => %{"launch_date" => "2026-12-08"}},
      @owner
    )

    assert {:error, %{code: :stale_inputs}} =
             Workspace.publish(draft.id, approved.version, @owner)

    assert Workspace.record!(doc.id).version == 1
  end

  test "competing approved drafts cannot overwrite each other" do
    %{task: task, doc: doc, draft: first} = draft_workspace()
    {:ok, second} = Workspace.create_draft(task.id, doc.id, "Other proposal\n", @agent)
    first = ready(first)
    second = ready(second)
    assert {:ok, _} = Workspace.publish(first.id, first.version, @owner)

    assert {:error, %{code: :target_changed}} =
             Workspace.publish(second.id, second.version, @owner)

    assert Workspace.record!(doc.id).body == first.body
  end

  test "published and rejected drafts are closed to edits" do
    %{task: task, doc: doc, draft: draft} = draft_workspace()
    approved = ready(draft)
    {:ok, published} = Workspace.publish(draft.id, approved.version, @owner)

    assert {:error, %{code: :closed}} =
             Workspace.update_draft(draft.id, published.version, "Lost", @agent)

    {:ok, other} = Workspace.create_draft(task.id, doc.id, "Other", @agent)
    {:ok, rejected} = Workspace.reject(other.id, other.version, @owner)

    assert {:error, %{code: :closed}} =
             Workspace.update_draft(other.id, rejected.version, "Lost", @agent)
  end

  test "stale draft revisions cannot overwrite a newer proposal" do
    %{draft: draft} = draft_workspace()
    assert {:ok, _} = Workspace.update_draft(draft.id, 1, "Newer proposal\n", @agent)

    assert {:error, %{code: :conflict}} =
             Workspace.update_draft(draft.id, 1, "Lost update", @owner)

    assert Workspace.draft!(draft.id).body == "Newer proposal\n"
  end

  test "evidence reports real whitespace failures and unexpected files" do
    %{draft: draft} = draft_workspace()
    {:ok, edited} = Workspace.update_draft(draft.id, 1, "Trailing whitespace   \n", @agent)
    File.write!(Path.join(edited.worktree["path"], "extra.txt"), "extra")
    {:ok, checked} = Workspace.run_checks(draft.id, edited.version, @owner)
    assert Enum.count(checked.checks, &(not &1["passed"])) == 2
    assert {:error, _} = Workspace.approve(draft.id, checked.version, @owner)
  end

  test "review comments have authenticated actor attribution" do
    %{draft: draft} = draft_workspace()
    assert {:ok, event} = Workspace.comment(draft.id, "Please explain the date change", @owner)
    assert event.actor["id"] == "owner"
    assert event.details["text"] == "Please explain the date change"
  end

  test "PubSub notifies other views after a successful mutation" do
    Phoenix.PubSub.subscribe(Meidan.PubSub, "workspace")
    workspace()
    assert_receive :workspace_changed
  end

  test "demo content is explicit and cannot overwrite existing work" do
    assert Workspace.snapshot().records == []
    assert {:ok, _} = Workspace.seed_demo(@owner)
    assert length(Workspace.snapshot().records) == 3
    assert {:error, %{code: :conflict}} = Workspace.seed_demo(@owner)
  end
end
