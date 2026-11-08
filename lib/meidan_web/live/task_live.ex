defmodule MeidanWeb.TaskLive do
  use MeidanWeb, :live_view
  import MeidanWeb.WorkspaceComponents
  alias Meidan.{Workspace, Vault, Accounts, RecordFields}
  @impl true
  def mount(%{"id" => id}, _, socket) do
    task = Workspace.record!(id)

    unless task.kind == "task",
      do: raise(Workspace.Error, code: :not_found, message: "Task not found.")

    if connected?(socket), do: Phoenix.PubSub.subscribe(Meidan.PubSub, "workspace")

    {:ok,
     socket
     |> assign(
       page_title: task.title,
       task: task,
       task_id: task.id,
       base_version: task.version,
       values: values(task),
       dirty: false,
       incoming: nil,
       link_values: %{"label" => "", "target_id" => "", "url" => ""}
     )
     |> sync()}
  end

  @impl true
  def handle_info(:workspace_changed, socket), do: {:noreply, sync(socket)}
  @impl true
  def handle_event("change", %{"task" => params}, socket),
    do: {:noreply, assign(socket, values: Map.merge(socket.assigns.values, params), dirty: true)}

  def handle_event("save", params, socket) do
    values = Map.merge(socket.assigns.values, params["task"] || %{})
    {executor_type, executor_id} = executor(values["executor"])
    owner = values["owner_member_id"]

    fields = %{
      "status" => values["status"],
      "acceptance" => values["acceptance"] || "",
      "due_date" => blank(values["due_date"]),
      "priority" => values["priority"] || "normal",
      "owner_member_id" => if(owner == "legacy", do: nil, else: blank(owner)),
      "owner" => if(owner == "legacy", do: socket.assigns.task.fields["owner"] || "", else: ""),
      "executor_type" => executor_type,
      "executor_id" => executor_id,
      "tag_ids" => Enum.reject(values["tag_ids"] || [], &(&1 == "")),
      "links" => values["links"] || [],
      "checklist" => values["checklist"] || []
    }

    case Workspace.update_record(
           socket.assigns.task_id,
           socket.assigns.base_version,
           %{"title" => values["title"], "body" => values["body"] || "", "fields" => fields},
           socket.assigns.actor
         ) do
      {:ok, task} ->
        {:noreply,
         socket
         |> assign(
           task: task,
           values: values(task),
           base_version: task.version,
           dirty: false,
           incoming: nil
         )
         |> sync()
         |> put_flash(:info, "Task saved.")}

      {:error, e} ->
        {:noreply, socket |> assign(values: values, dirty: true) |> put_flash(:error, e.message)}
    end
  end

  def handle_event("reload", _, socket) do
    task = Workspace.record!(socket.assigns.task_id)

    {:noreply,
     socket
     |> assign(
       task: task,
       values: values(task),
       base_version: task.version,
       dirty: false,
       incoming: nil
     )
     |> sync()}
  end

  def handle_event("link_change", %{"link" => params}, socket),
    do: {:noreply, assign(socket, link_values: params)}

  def handle_event("add_link", %{"link" => params}, socket) do
    target = blank(params["target_id"])
    url = blank(params["url"])

    link =
      %{"id" => Ecto.UUID.generate()}
      |> optional("label", blank(params["label"]))
      |> optional("target_id", target)
      |> optional("url", url)

    if target, do: RecordFields.reference!(target, ~w(document task project))

    unless (is_binary(target) and is_nil(url)) or
             (is_nil(target) and RecordFields.external_url?(url)),
           do:
             raise(Workspace.Error,
               code: :invalid,
               message: "Choose one internal page or a valid HTTP(S) URL."
             )

    {:noreply,
     pending(socket, "links", (socket.assigns.values["links"] || []) ++ [link])
     |> assign(link_values: %{"label" => "", "target_id" => "", "url" => ""})}
  rescue
    e in Workspace.Error -> {:noreply, put_flash(socket, :error, e.message)}
  end

  def handle_event("remove_link", %{"id" => id}, socket),
    do:
      {:noreply,
       pending(
         socket,
         "links",
         Enum.reject(socket.assigns.values["links"] || [], &(&1["id"] == id))
       )}

  def handle_event("add_check", %{"check" => %{"text" => text}}, socket) do
    if String.trim(text) == "",
      do: {:noreply, socket},
      else:
        {:noreply,
         pending(
           socket,
           "checklist",
           (socket.assigns.values["checklist"] || []) ++
             [%{"id" => Ecto.UUID.generate(), "text" => text, "done" => false}]
         )}
  end

  def handle_event("toggle_check", %{"id" => id}, socket) do
    items =
      Enum.map(socket.assigns.values["checklist"] || [], fn item ->
        if item["id"] == id, do: Map.update!(item, "done", &(not &1)), else: item
      end)

    {:noreply, pending(socket, "checklist", items)}
  end

  def handle_event("remove_check", %{"id" => id}, socket),
    do:
      {:noreply,
       pending(
         socket,
         "checklist",
         Enum.reject(socket.assigns.values["checklist"] || [], &(&1["id"] == id))
       )}

  def handle_event("new_tag", %{"tag" => params}, socket) do
    case Workspace.create_record(
           %{
             "kind" => "tag",
             "title" => params["title"],
             "fields" => %{
               "project_id" => socket.assigns.project.id,
               "color" => params["color"] || "#dce9de"
             }
           },
           socket.assigns.actor
         ) do
      {:ok, _} -> {:noreply, sync(socket)}
      {:error, e} -> {:noreply, put_flash(socket, :error, e.message)}
    end
  end

  def handle_event("comment", %{"note" => params}, socket) do
    mentions = Enum.reject(params["mention_ids"] || [], &(&1 == ""))

    case Workspace.task_comment(
           socket.assigns.task_id,
           params["text"],
           mentions,
           socket.assigns.actor
         ) do
      {:ok, _} -> {:noreply, sync(socket)}
      {:error, e} -> {:noreply, put_flash(socket, :error, e.message)}
    end
  end

  defp sync(socket) do
    task = Workspace.record!(socket.assigns.task_id)

    socket =
      if socket.assigns.dirty do
        assign(socket,
          incoming: if(task.version != socket.assigns.base_version, do: task.version)
        )
      else
        assign(socket, task: task, values: values(task), base_version: task.version)
      end

    assign(socket,
      project: Workspace.record!(task.fields["project_id"]),
      projects: Vault.projects(),
      members: Vault.members(),
      tags: Vault.tags(task.fields["project_id"]),
      pages: Vault.pages(),
      credentials: Accounts.list_tokens(socket.assigns.actor) |> Enum.reject(& &1.revoked_at),
      records: Workspace.snapshot().records,
      events: Workspace.history(task.id) |> Enum.filter(&(&1.kind == "task.comment")),
      proposals: Workspace.snapshot().drafts |> Enum.filter(&(&1.task_id == task.id))
    )
  end

  defp values(task) do
    fields = task.fields

    %{
      "title" => task.title,
      "body" => task.body,
      "status" => fields["status"] || "open",
      "acceptance" => fields["acceptance"] || "",
      "due_date" => fields["due_date"] || "",
      "priority" => fields["priority"] || "normal",
      "owner_member_id" =>
        fields["owner_member_id"] || if(fields["owner"] not in [nil, ""], do: "legacy", else: ""),
      "executor" =>
        if(fields["executor_id"],
          do: "#{fields["executor_type"]}:#{fields["executor_id"]}",
          else: ""
        ),
      "tag_ids" => fields["tag_ids"] || [],
      "links" => fields["links"] || [],
      "checklist" => fields["checklist"] || []
    }
  end

  defp pending(socket, field, value),
    do: assign(socket, values: Map.put(socket.assigns.values, field, value), dirty: true)

  defp optional(map, _, nil), do: map
  defp optional(map, key, value), do: Map.put(map, key, value)
  defp blank(value) when value in [nil, ""], do: nil
  defp blank(value), do: value
  defp executor(value) when value in [nil, ""], do: {nil, nil}

  defp executor(value) do
    case String.split(value, ":", parts: 2) do
      [kind, id] -> {kind, id}
      _ -> {"invalid", value}
    end
  end

  defp linked_record(records, id), do: Enum.find(records, &(&1.id == id))

  defp link_href(link, records),
    do:
      if(link["url"],
        do: link["url"],
        else: Vault.href(linked_record(records, link["target_id"]))
      )

  defp link_label(link, records),
    do:
      link["label"] ||
        if(link["url"],
          do: link["url"],
          else:
            case linked_record(records, link["target_id"]) do
              nil -> "Missing record"
              r -> r.title
            end
        )
end
