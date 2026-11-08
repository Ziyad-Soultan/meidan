defmodule Meidan.Workspace do
  @moduledoc "Durable records and the draft/check/approve/publish contract for one local workspace."
  import Ecto.Query
  alias Meidan.{Repo, Worktrees, Diff}
  alias Meidan.Workspace.{Record, Revision, Draft, Event}

  defmodule Error do
    defexception [:code, :message]
  end

  @field_names %{
    "project" => ~w(launch_date),
    "task" =>
      ~w(project_id status owner due_date acceptance owner_member_id executor_type executor_id priority tag_ids links checklist),
    "document" => ~w(project_id project_ids collection aliases folder),
    "member" => ~w(handle),
    "tag" => ~w(project_id color)
  }

  def create_record(attrs, actor),
    do:
      transaction(fn ->
        owner!(actor)
        insert_record!(attrs, actor)
      end)

  def update_record(id, version, attrs, actor) do
    transaction(fn ->
      owner!(actor)
      update_record!(id, version, attrs, actor)
    end)
  end

  def record!(id), do: get!(Record, id)
  def draft!(id), do: get!(Draft, id)

  def revision!(id, version) do
    valid_id!(id)

    case Repo.get_by(Revision, record_id: id, version: version) do
      nil -> fail!(:not_found, "Revision not found")
      revision -> revision.snapshot
    end
  end

  def snapshot do
    records = Repo.all(from r in Record, order_by: [asc: r.inserted_at, asc: r.id])
    indexed = Map.new(records, &{&1.id, &1})

    projected =
      Enum.map(records, fn
        %Record{kind: "task"} = task ->
          project = Map.fetch!(indexed, task.fields["project_id"])

          own_date =
            if task.fields["due_date"] in [nil, ""], do: nil, else: task.fields["due_date"]

          %{
            task
            | effective_due_date: own_date || project.fields["launch_date"],
              date_source: if(own_date, do: task.id, else: project.id)
          }

        record ->
          record
      end)

    %{
      records: projected,
      drafts: Repo.all(from d in Draft, order_by: [desc: d.inserted_at]),
      events: history()
    }
  end

  def history(id \\ nil) do
    query = from e in Event, order_by: [desc: e.id]

    query =
      if id do
        valid_id!(id)
        from(e in query, where: e.entity_id == ^id)
      else
        from(e in query, limit: 200)
      end

    query |> Repo.all() |> Enum.reverse()
  end

  def seed_demo(actor) do
    transaction(fn ->
      owner!(actor)

      if Repo.exists?(Record),
        do: fail!(:conflict, "Demo content can only be added to an empty workspace")

      project =
        insert_record!(
          %{
            "kind" => "project",
            "title" => "The next chapter",
            "fields" => %{"launch_date" => "2026-12-01"}
          },
          actor
        )

      task =
        insert_record!(
          %{
            "kind" => "task",
            "title" => "Prepare the launch page",
            "fields" => %{
              "project_id" => project.id,
              "status" => "in_progress",
              "owner" => "You",
              "acceptance" => "Use the current launch date. Keep the invitation clear."
            }
          },
          actor
        )

      document =
        insert_record!(
          %{
            "kind" => "document",
            "title" => "A place to begin",
            "body" =>
              "# A place to begin\n\nWe launch on December 1, 2026.\n\nA shared space for thoughtful work. Built with people, for people.\n",
            "fields" => %{"project_id" => project.id}
          },
          actor
        )

      %{project: project, task: task, document: document}
    end)
  end

  def create_draft(task_id, target_id, body, actor) do
    transaction(fn ->
      contributor!(actor)
      text!(body)
      target = record!(target_id)
      context = inputs!(task_id, target)
      id = Ecto.UUID.generate()
      worktree = Worktrees.create(artifacts_dir(), id, target.body, body)

      draft = %Draft{
        id: id,
        task_id: task_id,
        target_id: target_id,
        title: target.title,
        before: target.body,
        body: body,
        base_version: target.version,
        context: context,
        worktree: worktree,
        run_id: Ecto.UUID.generate(),
        created_by: actor_map(actor)
      }

      draft = %{draft | digest: proposal_digest(draft)} |> Repo.insert!()

      event!(id, "draft.created", actor, %{
        "task_id" => task_id,
        "target_id" => target_id,
        "run_id" => draft.run_id,
        "input_versions" => versions(context),
        "base_version" => target.version,
        "digest" => draft.digest,
        "body" => body,
        "worktree" => worktree
      })

      draft
    end)
  end

  def update_draft(id, version, body, actor) do
    transaction(fn ->
      contributor!(actor)
      draft = mutable!(id, version)
      edit_draft!(draft, body, actor, "draft.edited")
    end)
  end

  def refresh(id, version, actor) do
    transaction(fn ->
      contributor!(actor)
      draft = mutable!(id, version)
      target = record!(draft.target_id)

      if target.version != draft.base_version,
        do:
          fail!(
            :target_changed,
            "The target document changed. Start a new draft from its current revision."
          )

      draft =
        save_draft!(draft, %{
          context: inputs!(draft.task_id, target),
          status: "draft",
          approval: nil,
          checks: []
        })

      event!(id, "draft.inputs_refreshed", actor, %{
        "input_versions" => versions(draft.context),
        "digest" => draft.digest,
        "body_unchanged" => true
      })

      draft
    end)
  end

  def import_worktree(id, version, actor) do
    transaction(fn ->
      contributor!(actor)
      draft = mutable!(id, version)
      body = Worktrees.read(artifacts_dir(), id)
      draft = edit_draft!(draft, body, actor, "draft.edited")

      event!(id, "draft.worktree_imported", actor, %{
        "digest" => draft.digest,
        "file_author" => "unattributed external edit"
      })

      draft
    end)
  end

  def run_checks(id, version, actor) do
    transaction(fn ->
      contributor!(actor)
      draft = mutable!(id, version)
      artifact = safe_artifact(id)

      whitespace =
        try do
          Worktrees.check(artifacts_dir(), id)
        rescue
          e in Worktrees.Error -> %{"passed" => false, "output" => e.message}
        end

      results = [
        {"Input revisions", stale_inputs(draft) == [],
         "Compared every pinned input with its current workspace revision."},
        {"Artifact matches proposal", artifact["digest"] == Worktrees.sha(draft.body),
         "Compared the file digest with the reviewed proposal."},
        {"Git whitespace check", whitespace["passed"], whitespace["output"]},
        {"Document-only change set",
         not Map.has_key?(artifact, "error") and artifact["extra_files"] == [],
         Jason.encode!(artifact["extra_files"])}
      ]

      target = record!(draft.target_id)

      results =
        if Meidan.Vault.collection(target) in ~w(skills agents) do
          {passed, output} =
            try do
              Meidan.RecordFields.validate!(%{target | body: draft.body})
              {true, "Validated definition metadata and shared skill references."}
            rescue
              e in Error -> {false, e.message}
            end

          results ++ [{"Definition metadata", passed, output}]
        else
          results
        end

      checks =
        Enum.map(results, fn {name, passed, output} ->
          %{
            "id" => Ecto.UUID.generate(),
            "name" => name,
            "passed" => passed,
            "output" => output,
            "source" => "server",
            "digest" => draft.digest,
            "created_at" => timestamp(),
            "actor" => actor_map(actor)
          }
        end)

      draft = save_draft!(draft, %{checks: checks, approval: nil, status: "draft"})
      event!(id, "draft.checked", actor, %{"checks" => checks, "digest" => draft.digest})
      draft
    end)
  end

  def approve(id, version, actor) do
    transaction(fn ->
      owner!(actor)
      draft = mutable!(id, version)
      ensure_current!(draft)

      unless draft.checks != [] and
               Enum.all?(draft.checks, &(&1["passed"] and &1["digest"] == draft.digest)),
             do:
               fail!(
                 :checks_required,
                 "Run passing checks for this exact proposal before approval."
               )

      approval = %{
        "actor" => actor_map(actor),
        "digest" => draft.digest,
        "created_at" => timestamp(),
        "effect" => "Update the workspace document only. No Git merge or deployment."
      }

      draft = save_draft!(draft, %{status: "approved", approval: approval})
      event!(id, "draft.approved", actor, %{"approval" => approval})
      draft
    end)
  end

  def publish(id, version, actor) do
    transaction(fn ->
      owner!(actor)
      draft = draft!(id)

      if draft.status == "published" do
        draft
      else
        draft = mutable!(id, version)
        ensure_current!(draft)

        unless (draft.status == "approved" and draft.approval) &&
                 draft.approval["digest"] == draft.digest,
               do: fail!(:approval_required, "Approve this exact proposal before publication.")

        record =
          update_record!(draft.target_id, draft.base_version, %{"body" => draft.body}, actor)

        draft = save_draft!(draft, %{status: "published", published_version: record.version})

        event!(id, "draft.published", actor, %{
          "approval" => draft.approval,
          "target_id" => record.id,
          "published_version" => record.version,
          "digest" => draft.digest,
          "git_merged" => false,
          "deployed" => false
        })

        draft
      end
    end)
  end

  def reject(id, version, actor) do
    transaction(fn ->
      owner!(actor)
      draft = mutable!(id, version) |> save_draft!(%{status: "rejected", approval: nil})
      event!(id, "draft.rejected", actor, %{"digest" => draft.digest})
      draft
    end)
  end

  def comment(id, text, actor) do
    transaction(fn ->
      contributor!(actor)
      draft!(id)

      unless is_binary(text) and String.trim(text) != "" and byte_size(text) <= 5000,
        do: fail!(:invalid, "Comment must contain 1 to 5000 bytes of text.")

      event!(id, "draft.comment", actor, %{"text" => text})
    end)
  end

  def task_comment(id, text, mention_ids, actor) do
    transaction(fn ->
      contributor!(actor)
      task = record!(id)
      unless task.kind == "task", do: fail!(:invalid, "Select a task.")

      unless is_binary(text) and String.trim(text) != "" and byte_size(text) <= 5000,
        do: fail!(:invalid, "Comment must contain 1 to 5000 bytes of text.")

      Meidan.RecordFields.mentions!(mention_ids)

      event!(id, "task.comment", actor, %{"text" => text, "mention_ids" => Enum.uniq(mention_ids)})
    end)
  end

  def review!(id) do
    draft = draft!(id)
    artifact = safe_artifact(id)
    rows = Diff.rows(draft.before, draft.body)

    %{
      draft: draft,
      task: record!(draft.task_id),
      target: record!(draft.target_id),
      stale_inputs: stale_inputs(draft),
      artifact: artifact,
      out_of_sync: artifact["digest"] != Worktrees.sha(draft.body),
      rows: rows,
      additions: Enum.count(rows, &(&1.kind in ["insert", "replace"])),
      deletions: Enum.count(rows, &(&1.kind in ["delete", "replace"])),
      events: history(id)
    }
  end

  def record_snapshot(record) do
    %{
      "id" => record.id,
      "kind" => record.kind,
      "title" => record.title,
      "body" => record.body,
      "fields" => record.fields,
      "version" => record.version,
      "updated_at" => DateTime.to_iso8601(record.updated_at),
      "updated_by" => record.updated_by
    }
  end

  def artifacts_dir, do: Path.join(Application.fetch_env!(:meidan, :data_dir), "artifacts")

  defp transaction(fun) do
    result =
      Repo.transaction(fn ->
        # The first prototype has one workspace. This serializes its writers across processes/nodes.
        # Source changes and approval validation participate in the same lock protocol.
        Ecto.Adapters.SQL.query!(Repo, "SELECT pg_advisory_xact_lock($1)", [7_384_191])
        fun.()
      end)

    case result do
      {:ok, value} ->
        Phoenix.PubSub.broadcast(Meidan.PubSub, "workspace", :workspace_changed)
        {:ok, value}

      other ->
        other
    end
  rescue
    e in Error -> {:error, e}
    e in Worktrees.Error -> {:error, %Error{code: :artifact_error, message: e.message}}
  end

  defp insert_record!(attrs, actor) do
    attrs = attrs!(attrs, ~w(kind title body fields))

    record = %Record{
      kind: attrs["kind"],
      title: attrs["title"],
      body: attrs["body"] || "",
      fields: attrs["fields"] || %{},
      updated_by: actor_map(actor)
    }

    validate_record!(record)
    record = Repo.insert!(record)
    revision!(record)
    event!(record.id, "record.created", actor, %{"snapshot" => record_snapshot(record)})
    record
  end

  defp update_record!(id, version, attrs, actor) do
    record = record!(id)
    expected!(record.version, version)
    attrs = attrs!(attrs, ~w(title body fields))
    before = record_snapshot(record)

    fields =
      case Map.fetch(attrs, "fields") do
        {:ok, values} when is_map(values) -> Map.merge(record.fields, values)
        :error -> record.fields
        _ -> fail!(:invalid, "Fields must be a map.")
      end

    candidate = %{
      record
      | title: Map.get(attrs, "title", record.title),
        body: Map.get(attrs, "body", record.body),
        fields: fields,
        version: record.version + 1,
        updated_by: actor_map(actor)
    }

    validate_record!(candidate)

    record =
      record
      |> Ecto.Changeset.change(
        Map.take(Map.from_struct(candidate), [:title, :body, :fields, :version, :updated_by])
      )
      |> Repo.update!()

    revision!(record)

    event!(id, "record.updated", actor, %{
      "before" => before,
      "snapshot" => record_snapshot(record)
    })

    record
  end

  defp validate_record!(record) do
    allowed = @field_names[record.kind]

    unless allowed && is_map(record.fields) &&
             Enum.all?(Map.keys(record.fields), &(&1 in allowed)),
           do: fail!(:invalid, "Unknown record kind or fields.")

    unless is_binary(record.title) and String.trim(record.title) != "" and
             String.length(record.title) <= 200,
           do: fail!(:invalid, "Title must contain 1 to 200 characters.")

    text!(record.body)

    for key <- ~w(launch_date due_date), value = record.fields[key], value not in [nil, ""] do
      unless is_binary(value) and Regex.match?(~r/\A\d{4}-\d{2}-\d{2}\z/, value) and
               match?({:ok, _}, Date.from_iso8601(value)),
             do: fail!(:invalid, "Dates must use YYYY-MM-DD.")
    end

    if record.kind in ~w(task tag) or
         (record.kind == "document" and record.fields["project_id"] != nil) do
      project = get_project!(record.fields["project_id"])

      unless project.kind == "project",
        do: fail!(:invalid, "Project reference must identify a project.")
    end

    if record.kind == "task" and
         Map.get(record.fields, "status", "open") not in ~w(open in_progress review done),
       do: fail!(:invalid, "Invalid task status.")

    for key <- ~w(owner acceptance), value = record.fields[key], value != nil do
      unless is_binary(value) and byte_size(value) <= 5000,
        do: fail!(:invalid, "Invalid task text.")
    end

    Meidan.RecordFields.validate!(record)
  end

  defp get_project!(id) do
    case Ecto.UUID.cast(id) do
      {:ok, _} -> Repo.get(Record, id) || fail!(:invalid, "Select an existing project.")
      _ -> fail!(:invalid, "Select an existing project.")
    end
  end

  defp revision!(record),
    do:
      Repo.insert!(%Revision{
        record_id: record.id,
        version: record.version,
        snapshot: record_snapshot(record)
      })

  defp inputs!(task_id, target) do
    task = record!(task_id)

    unless task.kind == "task" and target.kind == "document",
      do: fail!(:invalid, "Drafts need a task and a document.")

    projects = Meidan.Vault.project_ids(target)

    unless projects == [] or task.fields["project_id"] in projects,
      do: fail!(:invalid, "Task and document must belong to the same project.")

    project = record!(task.fields["project_id"])

    linked =
      (Meidan.Vault.reference_ids(task) ++ Meidan.Vault.reference_ids(target))
      |> Enum.uniq()
      |> Enum.reject(&(&1 in [task.id, project.id, target.id]))
      |> Enum.map(fn id ->
        case Ecto.UUID.cast(id) do
          {:ok, _} -> Repo.get(Record, id)
          _ -> nil
        end
      end)
      |> Enum.reject(&is_nil/1)

    [task, project | linked] |> Map.new(&{&1.id, record_snapshot(&1)})
  end

  defp mutable!(id, version) do
    draft = draft!(id)
    if draft.status in ~w(published rejected), do: fail!(:closed, "This draft is closed.")
    expected!(draft.version, version)
    draft
  end

  defp edit_draft!(draft, body, actor, kind) do
    text!(body)
    Worktrees.write(artifacts_dir(), draft.id, body)
    before = draft.body
    draft = save_draft!(draft, %{body: body, status: "draft", approval: nil, checks: []})

    event!(draft.id, kind, actor, %{
      "before" => before,
      "body" => body,
      "digest" => draft.digest,
      "version" => draft.version
    })

    draft
  end

  defp save_draft!(draft, attrs) do
    candidate = struct(draft, attrs)
    attrs = Map.merge(attrs, %{version: draft.version + 1, digest: proposal_digest(candidate)})
    draft |> Ecto.Changeset.change(attrs) |> Repo.update!()
  end

  defp proposal_digest(draft) do
    %{
      body: draft.body,
      target_id: draft.target_id,
      base_version: draft.base_version,
      context: draft.context
    }
    |> :erlang.term_to_binary([:deterministic])
    |> Worktrees.sha()
  end

  defp stale_inputs(draft) do
    expected =
      Map.put(draft.context, draft.target_id, %{
        "version" => draft.base_version,
        "title" => draft.title,
        "body" => draft.before
      })

    Enum.flat_map(expected, fn {id, snapshot} ->
      current = record!(id)

      own_publication =
        id == draft.target_id and draft.status == "published" and
          current.version == draft.published_version

      if current.version != snapshot["version"] and not own_publication do
        [
          %{
            "id" => id,
            "title" => current.title,
            "expected" => snapshot["version"],
            "current" => current.version,
            "is_target" => id == draft.target_id,
            "snapshot" => snapshot,
            "current_snapshot" => record_snapshot(current)
          }
        ]
      else
        []
      end
    end)
  end

  defp ensure_current!(draft) do
    stale = stale_inputs(draft)

    cond do
      Enum.any?(stale, & &1["is_target"]) ->
        fail!(
          :target_changed,
          "The target document changed. Create a new draft from its current revision."
        )

      stale != [] ->
        fail!(
          :stale_inputs,
          "This draft has stale inputs. Refresh them explicitly and review the proposal."
        )

      true ->
        :ok
    end

    artifact = Worktrees.review(artifacts_dir(), draft.id)

    if artifact["digest"] != Worktrees.sha(draft.body),
      do:
        fail!(
          :worktree_changed,
          "The worktree changed. Import and review its current content first."
        )

    if artifact["extra_files"] != [],
      do: fail!(:unexpected_files, "The worktree contains files outside this document proposal.")
  end

  defp safe_artifact(id) do
    Worktrees.review(artifacts_dir(), id)
  rescue
    e in Worktrees.Error ->
      %{"error" => e.message, "unified" => "", "digest" => nil, "extra_files" => []}
  end

  defp event!(id, kind, actor, details),
    do: Repo.insert!(%Event{entity_id: id, kind: kind, actor: actor_map(actor), details: details})

  defp versions(context), do: Map.new(context, fn {id, snapshot} -> {id, snapshot["version"]} end)
  defp timestamp, do: DateTime.utc_now() |> DateTime.to_iso8601()

  defp text!(body) do
    unless is_binary(body) and byte_size(body) <= 100_000 and String.valid?(body),
      do: fail!(:invalid, "Body must be UTF-8 text of at most 100 KB.")
  end

  defp attrs!(attrs, allowed) do
    unless is_map(attrs) and Enum.all?(Map.keys(attrs), &(&1 in allowed)),
      do: fail!(:invalid, "Unknown fields in request.")

    attrs
  end

  defp expected!(actual, expected) do
    unless is_integer(expected) and expected > 0,
      do: fail!(:invalid, "An expected revision is required.")

    if actual != expected,
      do: fail!(:conflict, "This item changed. Reload its current revision before saving.")
  end

  defp get!(schema, id) do
    valid_id!(id)
    Repo.get(schema, id) || fail!(:not_found, "Item not found.")
  end

  defp valid_id!(id),
    do: if(not match?({:ok, _}, Ecto.UUID.cast(id)), do: fail!(:not_found, "Item not found."))

  defp actor_map(actor) do
    Map.new([:id, :name, :role], fn key ->
      {to_string(key), Map.get(actor, key) || Map.get(actor, to_string(key))}
    end)
  end

  defp contributor!(actor) do
    unless actor_map(actor)["role"] in ~w(owner agent),
      do: fail!(:forbidden, "A workspace credential is required.")
  end

  defp owner!(actor),
    do:
      if(actor_map(actor)["role"] != "owner",
        do: fail!(:forbidden, "Only the workspace owner can do that.")
      )

  defp fail!(code, message), do: raise(Error, code: code, message: message)
end
