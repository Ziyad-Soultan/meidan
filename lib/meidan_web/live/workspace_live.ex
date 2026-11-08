defmodule MeidanWeb.WorkspaceLive do
  use MeidanWeb, :live_view
  alias Meidan.{Workspace, Accounts}
  import MeidanWeb.WorkspaceComponents

  @impl true
  def mount(params, _, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Meidan.PubSub, "workspace")
      Process.send_after(self(), :poll_artifact, 2000)
    end

    socket =
      assign(socket,
        page_title: "Workspace",
        tab:
          if(params["view"] in ~w(board calendar documents reviews activity),
            do: params["view"],
            else: "board"
          ),
        diff_mode: "split",
        selected_project: params["project_id"],
        selected_document: nil,
        selected_draft: nil,
        review: nil,
        incoming_revision: nil,
        editor_text: "",
        editor_version: nil,
        editor_dirty: false,
        project_dirty: false,
        project_date: "",
        project_version: nil,
        modal: nil,
        record_values: %{},
        detail: nil,
        new_token: nil,
        credentials: [],
        token_name: "",
        comment_text: ""
      )

    socket = sync(socket)
    socket = if params["draft_id"], do: load_review(socket, params["draft_id"]), else: socket
    socket = if params["new"] == "project", do: assign(socket, modal: "project"), else: socket

    socket =
      if params["connect"] == "1",
        do:
          assign(socket,
            modal: "credentials",
            credentials: Accounts.list_tokens(socket.assigns.actor)
          ),
        else: socket

    {:ok, socket}
  end

  @impl true
  def handle_info(:workspace_changed, socket), do: {:noreply, sync(socket)}

  def handle_info(:poll_artifact, socket) do
    Process.send_after(self(), :poll_artifact, 2000)
    {:noreply, sync(socket)}
  end

  @impl true
  def handle_event("tab", %{"tab" => tab}, socket)
      when tab in ~w(board calendar documents reviews activity),
      do: {:noreply, assign(socket, :tab, tab)}

  def handle_event("seed_demo", _, socket) do
    case Workspace.seed_demo(socket.assigns.actor) do
      {:ok, _} -> {:noreply, sync(socket)}
      {:error, error} -> {:noreply, error(socket, error)}
    end
  end

  def handle_event("select_project", %{"id" => id}, socket) do
    if socket.assigns.editor_dirty or socket.assigns.project_dirty do
      {:noreply, put_flash(socket, :error, "Save your local edits before changing projects.")}
    else
      {:noreply,
       socket
       |> assign(
         selected_project: id,
         selected_document: nil,
         selected_draft: nil,
         review: nil,
         incoming_revision: nil,
         project_version: nil
       )
       |> sync()}
    end
  end

  def handle_event("project_change", %{"project" => params}, socket),
    do: {:noreply, assign(socket, project_date: params["launch_date"], project_dirty: true)}

  def handle_event("project_save", %{"project" => params}, socket) do
    project = socket.assigns.project

    result =
      Workspace.update_record(
        project.id,
        socket.assigns.project_version,
        %{"fields" => %{"launch_date" => blank(params["launch_date"])}},
        socket.assigns.actor
      )

    case result do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(project_dirty: false)
         |> sync()
         |> put_flash(:info, "Launch date updated.")}

      {:error, e} ->
        {:noreply, error(socket, e)}
    end
  end

  def handle_event(
        "task_status",
        %{"task_id" => id, "version" => version, "status" => status},
        socket
      ) do
    case Workspace.update_record(
           id,
           integer(version),
           %{"fields" => %{"status" => status}},
           socket.assigns.actor
         ) do
      {:ok, _} -> {:noreply, sync(socket)}
      {:error, e} -> {:noreply, error(socket, e)}
    end
  end

  def handle_event("new_record", %{"kind" => kind}, socket)
      when kind in ~w(project task document),
      do: {:noreply, assign(socket, modal: kind, record_values: %{})}

  def handle_event("record_change", %{"record" => params}, socket),
    do: {:noreply, assign(socket, :record_values, params)}

  def handle_event("save_record", %{"record" => params}, socket) do
    kind = socket.assigns.modal

    fields =
      case kind do
        "project" ->
          %{"launch_date" => blank(params["launch_date"])}

        "task" ->
          %{
            "project_id" => params["project_id"] || socket.assigns.selected_project,
            "status" => "open",
            "owner" => params["owner"] || "",
            "acceptance" => params["acceptance"] || ""
          }

        "document" ->
          %{"project_id" => params["project_id"] || socket.assigns.selected_project}

        _ ->
          %{}
      end

    attrs = %{
      "kind" => kind,
      "title" => params["title"],
      "body" => params["body"] || "",
      "fields" => fields
    }

    case Workspace.create_record(attrs, socket.assigns.actor) do
      {:ok, record} ->
        socket = assign(socket, modal: nil, record_values: %{})

        socket =
          case kind do
            "project" ->
              assign(socket,
                selected_project: record.id,
                selected_document: nil,
                project_dirty: false,
                project_version: nil,
                tab: "board"
              )

            "document" ->
              assign(socket, selected_document: record.id, tab: "documents")

            _ ->
              assign(socket, :tab, "board")
          end

        {:noreply, sync(socket)}

      {:error, e} ->
        {:noreply, socket |> assign(:record_values, params) |> error(e)}
    end
  end

  def handle_event("close_modal", _, socket),
    do: {:noreply, assign(socket, modal: nil, new_token: nil)}

  def handle_event("document", %{"id" => id}, socket),
    do: {:noreply, socket |> assign(selected_document: id, tab: "documents") |> sync()}

  def handle_event("create_draft", %{"task_id" => task_id}, socket) do
    document = socket.assigns.document

    if document do
      case Workspace.create_draft(task_id, document.id, document.body, socket.assigns.actor) do
        {:ok, draft} ->
          {:noreply, socket |> assign(tab: "reviews") |> sync() |> load_review(draft.id)}

        {:error, e} ->
          {:noreply, error(socket, e)}
      end
    else
      {:noreply, put_flash(socket, :error, "Create a document first.")}
    end
  end

  def handle_event("review", %{"id" => id}, socket) do
    if socket.assigns.editor_dirty do
      {:noreply,
       put_flash(socket, :error, "Save your local proposal before opening another draft.")}
    else
      {:noreply, socket |> assign(:tab, "reviews") |> load_review(id)}
    end
  end

  def handle_event("diff_mode", %{"mode" => mode}, socket) when mode in ~w(split unified preview),
    do: {:noreply, assign(socket, :diff_mode, mode)}

  def handle_event("editor_change", %{"proposal" => params}, socket),
    do: {:noreply, assign(socket, editor_text: params["body"], editor_dirty: true)}

  def handle_event("save_proposal", %{"proposal" => params}, socket) do
    result =
      Workspace.update_draft(
        socket.assigns.selected_draft,
        socket.assigns.editor_version,
        params["body"],
        socket.assigns.actor
      )

    {:noreply, draft_result(socket, result)}
  end

  def handle_event("load_new_revision", _, socket),
    do: {:noreply, load_review(socket, socket.assigns.selected_draft)}

  def handle_event("draft_action", %{"action" => action}, socket)
      when action in ~w(checks refresh import approve publish reject) do
    draft = socket.assigns.review.draft

    result =
      case action do
        "checks" -> Workspace.run_checks(draft.id, draft.version, socket.assigns.actor)
        "refresh" -> Workspace.refresh(draft.id, draft.version, socket.assigns.actor)
        "import" -> Workspace.import_worktree(draft.id, draft.version, socket.assigns.actor)
        "approve" -> Workspace.approve(draft.id, draft.version, socket.assigns.actor)
        "publish" -> Workspace.publish(draft.id, draft.version, socket.assigns.actor)
        "reject" -> Workspace.reject(draft.id, draft.version, socket.assigns.actor)
      end

    {:noreply, draft_result(socket, result)}
  end

  def handle_event("comment", %{"comment" => params}, socket) do
    case Workspace.comment(socket.assigns.selected_draft, params["text"], socket.assigns.actor) do
      {:ok, _} -> {:noreply, socket |> assign(:comment_text, "") |> sync()}
      {:error, e} -> {:noreply, error(socket, e)}
    end
  end

  def handle_event("inspect_source", %{"id" => id, "version" => version}, socket) do
    version = integer(version)
    detail = %{title: "Pinned revision #{version}", data: Workspace.revision!(id, version)}
    {:noreply, assign(socket, :detail, detail)}
  end

  def handle_event("inspect_event", %{"id" => id}, socket) do
    events =
      socket.assigns.events ++
        if(socket.assigns.review, do: socket.assigns.review.events, else: [])

    event = Enum.find(events, &(&1.id == integer(id)))

    {:noreply,
     assign(
       socket,
       :detail,
       if(event, do: %{title: event_label(event.kind), data: event.details})
     )}
  end

  def handle_event("close_detail", _, socket), do: {:noreply, assign(socket, :detail, nil)}

  def handle_event("credentials", _, socket),
    do:
      {:noreply,
       assign(socket,
         modal: "credentials",
         new_token: nil,
         credentials: Accounts.list_tokens(socket.assigns.actor)
       )}

  def handle_event("create_token", %{"credential" => %{"name" => name} = params}, socket) do
    case Accounts.create_token(name, socket.assigns.actor, Map.get(params, "access", "propose")) do
      {:ok, token} ->
        {:noreply,
         assign(socket, new_token: token, credentials: Accounts.list_tokens(socket.assigns.actor))}

      {:error, e} ->
        {:noreply, error(socket, e)}
    end
  end

  def handle_event("revoke_token", %{"id" => id}, socket) do
    case Accounts.revoke_token(id, socket.assigns.actor) do
      {:ok, _} ->
        {:noreply,
         assign(socket, new_token: nil, credentials: Accounts.list_tokens(socket.assigns.actor))}

      {:error, e} ->
        {:noreply, error(socket, e)}
    end
  end

  defp sync(socket) do
    state = Workspace.snapshot()
    projects = Enum.filter(state.records, &(&1.kind == "project"))

    project =
      Enum.find(projects, &(&1.id == socket.assigns.selected_project)) || List.first(projects)

    project_id = if project, do: project.id

    tasks =
      Enum.filter(state.records, &(&1.kind == "task" and &1.fields["project_id"] == project_id))

    documents =
      Enum.filter(
        state.records,
        &(&1.kind == "document" and project_id in Meidan.Vault.project_ids(&1))
      )

    document =
      Enum.find(documents, &(&1.id == socket.assigns.selected_document)) || List.first(documents)

    task_ids = MapSet.new(tasks, & &1.id)
    drafts = Enum.filter(state.drafts, &MapSet.member?(task_ids, &1.task_id))

    socket =
      assign(socket,
        records: state.records,
        events: state.events,
        projects: projects,
        project: project,
        selected_project: project_id,
        tasks: tasks,
        documents: documents,
        drafts: drafts,
        document: document,
        selected_document: if(document, do: document.id)
      )

    socket =
      if project != nil and not socket.assigns.project_dirty do
        assign(socket,
          project_date: project.fields["launch_date"] || "",
          project_version: project.version
        )
      else
        socket
      end

    if socket.assigns.selected_draft do
      latest = Workspace.review!(socket.assigns.selected_draft)
      old = socket.assigns.review

      if old && latest.draft.version != old.draft.version do
        assign(socket, :incoming_revision, latest.draft.version)
      else
        assign(socket, :review, latest)
      end
    else
      socket
    end
  end

  defp load_review(socket, id) do
    review = Workspace.review!(id)

    assign(socket,
      selected_draft: id,
      review: review,
      incoming_revision: nil,
      editor_text: review.draft.body,
      editor_version: review.draft.version,
      editor_dirty: false
    )
  end

  defp draft_result(socket, {:ok, draft}), do: socket |> sync() |> load_review(draft.id)
  defp draft_result(socket, {:error, e}), do: error(socket, e)
  defp error(socket, e), do: put_flash(socket, :error, e.message)
  defp blank(value) when value in [nil, ""], do: nil
  defp blank(value), do: value
  defp integer(value) when is_integer(value), do: value

  defp integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _ -> 0
    end
  end

  defp integer(_), do: 0
  defp closed?(review), do: review.draft.status in ~w(published rejected)

  defp blocked?(review, incoming, dirty),
    do:
      closed?(review) or incoming != nil or dirty or review.out_of_sync or
        review.stale_inputs != [] or review.artifact["extra_files"] != []

  defp checks_passed?(review),
    do:
      review.draft.checks != [] and
        Enum.all?(review.draft.checks, &(&1["passed"] and &1["digest"] == review.draft.digest))

  defp target_changed?(review), do: Enum.any?(review.stale_inputs, & &1["is_target"])

  defp title(tab),
    do:
      %{
        "board" => "Board",
        "calendar" => "Calendar",
        "documents" => "Documents",
        "reviews" => "Reviews",
        "activity" => "Activity"
      }[tab]

  defp status_label(status),
    do:
      %{
        "open" => "To do",
        "in_progress" => "In progress",
        "review" => "In review",
        "done" => "Done",
        "draft" => "Draft",
        "approved" => "Approved",
        "published" => "Published",
        "rejected" => "Rejected"
      }[status] || status

  defp event_label(kind),
    do:
      %{
        "record.created" => "Record created",
        "record.updated" => "Shared record updated",
        "draft.created" => "Draft started",
        "draft.edited" => "Proposal revised",
        "draft.inputs_refreshed" => "Inputs refreshed",
        "draft.checked" => "Checks recorded",
        "draft.approved" => "Proposal approved",
        "draft.published" => "Document published",
        "draft.rejected" => "Draft rejected",
        "draft.comment" => "Review comment",
        "draft.worktree_imported" => "External file imported",
        "credential.created" => "Agent connected",
        "credential.revoked" => "Agent credential revoked"
      }[kind] || kind

  defp date_label(nil), do: "No date"
  defp date_label(""), do: "No date"

  defp date_label(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> Calendar.strftime(date, "%b %d, %Y")
      _ -> value
    end
  end

  defp time_label(value), do: Calendar.strftime(value, "%H:%M:%S UTC")

  defp calendar_days(project) do
    date =
      case Date.from_iso8601(project.fields["launch_date"] || "") do
        {:ok, date} -> date
        _ -> Date.utc_today()
      end

    first = Date.beginning_of_month(date)
    start = Date.add(first, 1 - Date.day_of_week(first))
    {Calendar.strftime(date, "%B %Y"), for(i <- 0..41, do: Date.add(start, i))}
  end

  defp pretty(value), do: Jason.encode!(value, pretty: true)
  defp short_id(id), do: String.slice(id, 0, 8)

  attr :body, :string, required: true

  defp preview(assigns) do
    ~H"""
    <article class="markdown-preview">{Meidan.Vault.render(@body)}</article>
    """
  end

  defp task_owner(task, records) do
    case Enum.find(records, &(&1.id == task.fields["owner_member_id"])) do
      nil -> if task.fields["owner"] in [nil, ""], do: "Unassigned", else: task.fields["owner"]
      member -> member.title
    end
  end

  defp task_tags(task, records),
    do: Enum.filter(records, &(&1.id in (task.fields["tag_ids"] || [])))
end
