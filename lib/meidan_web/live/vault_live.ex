defmodule MeidanWeb.VaultLive do
  use MeidanWeb, :live_view
  import MeidanWeb.WorkspaceComponents
  alias Meidan.{Workspace, Vault}
  @impl true
  def mount(_, _, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Meidan.PubSub, "workspace")

    {:ok,
     socket
     |> assign(
       page_title: "Vault",
       collection: "pages",
       q: "",
       project_filter: "",
       page: nil,
       page_id: nil,
       editing: false,
       dirty: false,
       base_version: nil,
       incoming: nil,
       values: %{},
       member_id: nil,
       member_version: nil,
       focus: nil,
       map_all: false,
       map_focus: nil,
       show_import: false
     )
     |> allow_upload(:markdown,
       accept: ~w(.md .markdown),
       max_entries: 1,
       max_file_size: 100_000,
       auto_upload: true
     )
     |> sync()}
  end

  @impl true
  def handle_params(params, _, socket) do
    collection =
      if socket.assigns.live_action == :map,
        do: "map",
        else: Map.get(params, "collection", "pages")

    collection =
      if collection in ~w(pages skills agents members map), do: collection, else: "pages"

    page = if params["id"], do: Vault.page!(params["id"])

    socket =
      socket
      |> assign(
        collection: if(page, do: Vault.collection(page), else: collection),
        page: page,
        page_id: if(page, do: page.id),
        q: "",
        project_filter: "",
        editing: false,
        dirty: false,
        incoming: nil,
        focus: params["focus"],
        map_all: params["all"] == "1",
        member_id: nil
      )
      |> sync()

    {:noreply, socket}
  rescue
    e in Workspace.Error ->
      {:noreply, socket |> put_flash(:error, e.message) |> push_navigate(to: "/vault")}
  end

  @impl true
  def handle_info(:workspace_changed, socket), do: {:noreply, sync(socket)}
  @impl true
  def handle_event("search", %{"filter" => params}, socket),
    do:
      {:noreply,
       socket
       |> assign(q: params["q"] || "", project_filter: params["project_id"] || "")
       |> sync()}

  def handle_event("focus_map", %{"map" => %{"focus" => focus}}, socket) do
    to =
      if focus == "all",
        do: "/vault/map?all=1",
        else: "/vault/map?focus=" <> URI.encode_www_form(focus)

    {:noreply, push_patch(socket, to: to)}
  end

  def handle_event("new_page", _, socket) do
    collection =
      if socket.assigns.collection in ~w(pages skills agents),
        do: socket.assigns.collection,
        else: "pages"

    body =
      case collection do
        "skills" ->
          "---\nname: new-skill\ndescription: Describe when to use this skill.\n---\n\n# Procedure\n\n"

        "agents" ->
          "---\nname: new-agent\ndescription: Describe this role.\nskills: []\n---\n\n# Responsibilities\n\n"

        _ ->
          ""
      end

    {:noreply,
     assign(socket,
       collection: collection,
       page: nil,
       page_id: nil,
       editing: true,
       dirty: false,
       base_version: nil,
       incoming: nil,
       values: %{
         "title" => "",
         "body" => body,
         "folder" => "",
         "aliases" => "",
         "project_ids" => []
       }
     )}
  end

  def handle_event("edit", _, socket),
    do:
      {:noreply,
       assign(socket,
         editing: true,
         dirty: false,
         base_version: socket.assigns.page.version,
         incoming: nil,
         values: form_values(socket.assigns.page)
       )}

  def handle_event("page_change", %{"page" => params}, socket),
    do: {:noreply, assign(socket, values: Map.merge(socket.assigns.values, params), dirty: true)}

  def handle_event("save_page", %{"page" => params}, socket) do
    values = Map.merge(socket.assigns.values, params)

    attrs = %{
      "title" => values["title"],
      "body" => values["body"] || "",
      "fields" => %{
        "project_id" => nil,
        "project_ids" => Enum.reject(values["project_ids"] || [], &(&1 == "")),
        "collection" => socket.assigns.collection,
        "folder" => values["folder"] || "",
        "aliases" =>
          String.split(values["aliases"] || "", ",", trim: true) |> Enum.map(&String.trim/1)
      }
    }

    result =
      if socket.assigns.page_id,
        do:
          Workspace.update_record(
            socket.assigns.page_id,
            socket.assigns.base_version,
            attrs,
            socket.assigns.actor
          ),
        else: Workspace.create_record(Map.put(attrs, "kind", "document"), socket.assigns.actor)

    case result do
      {:ok, page} ->
        {:noreply,
         socket
         |> assign(dirty: false, editing: false)
         |> put_flash(:info, "Published revision #{page.version}.")
         |> push_navigate(to: "/vault/#{page.id}")}

      {:error, e} ->
        {:noreply, socket |> assign(values: values, dirty: true) |> put_flash(:error, e.message)}
    end
  end

  def handle_event("reload", _, socket) do
    page = Vault.page!(socket.assigns.page_id)

    {:noreply,
     socket
     |> assign(
       page: page,
       base_version: page.version,
       values: form_values(page),
       dirty: false,
       incoming: nil
     )
     |> sync()}
  end

  def handle_event("cancel_edit", _, socket),
    do: {:noreply, assign(socket, editing: false, dirty: false, incoming: nil)}

  def handle_event("save_member", %{"member" => params}, socket) do
    attrs = %{"title" => params["title"], "fields" => %{"handle" => params["handle"]}}

    result =
      if socket.assigns.member_id,
        do:
          Workspace.update_record(
            socket.assigns.member_id,
            socket.assigns.member_version,
            attrs,
            socket.assigns.actor
          ),
        else: Workspace.create_record(Map.put(attrs, "kind", "member"), socket.assigns.actor)

    case result do
      {:ok, _} -> {:noreply, socket |> assign(member_id: nil, member_version: nil) |> sync()}
      {:error, e} -> {:noreply, put_flash(socket, :error, e.message)}
    end
  end

  def handle_event("edit_member", %{"id" => id}, socket) do
    member = Workspace.record!(id)
    {:noreply, assign(socket, member_id: member.id, member_version: member.version)}
  end

  def handle_event("draft", %{"task_id" => task_id}, socket) do
    page = socket.assigns.page

    case Workspace.create_draft(task_id, page.id, page.body, socket.assigns.actor) do
      {:ok, draft} ->
        task = Workspace.record!(task_id)

        {:noreply,
         push_navigate(socket,
           to: "/?project_id=#{task.fields["project_id"]}&view=reviews&draft_id=#{draft.id}"
         )}

      {:error, e} ->
        {:noreply, put_flash(socket, :error, e.message)}
    end
  end

  def handle_event("show_import", _, socket),
    do: {:noreply, assign(socket, :show_import, not socket.assigns.show_import)}

  def handle_event("validate_upload", _, socket), do: {:noreply, socket}

  def handle_event("import", _, socket) do
    imported =
      consume_uploaded_entries(socket, :markdown, fn %{path: path}, entry ->
        {:ok, {entry.client_name, File.read!(path)}}
      end)

    case imported do
      [{name, body}] ->
        collection =
          if socket.assigns.collection in ~w(skills agents),
            do: socket.assigns.collection,
            else: "pages"

        case Workspace.create_record(
               %{
                 "kind" => "document",
                 "title" => Path.rootname(name),
                 "body" => body,
                 "fields" => %{"collection" => collection}
               },
               socket.assigns.actor
             ) do
          {:ok, page} -> {:noreply, push_navigate(socket, to: "/vault/#{page.id}")}
          {:error, e} -> {:noreply, put_flash(socket, :error, e.message)}
        end

      _ ->
        {:noreply, put_flash(socket, :error, "Choose one Markdown file to import.")}
    end
  end

  defp sync(socket) do
    projects = Vault.projects()
    members = Vault.members()
    all_pages = Vault.pages()

    pages =
      Vault.pages(%{
        "collection" => socket.assigns.collection,
        "q" => socket.assigns.q,
        "project_id" => socket.assigns.project_filter
      })

    page = if socket.assigns.page_id, do: Vault.page!(socket.assigns.page_id)

    socket =
      if page && socket.assigns.editing do
        if page.version != socket.assigns.base_version,
          do: assign(socket, :incoming, page.version),
          else: socket
      else
        assign(socket, :page, page)
      end

    eligible =
      if page,
        do:
          Workspace.snapshot().records
          |> Enum.filter(
            &(&1.kind == "task" and
                (Vault.project_ids(page) == [] or
                   &1.fields["project_id"] in Vault.project_ids(page)))
          ),
        else: []

    {map_focus, graph} =
      if socket.assigns.collection == "map" do
        graph = Vault.graph(socket.assigns.focus)

        if socket.assigns.focus in [nil, ""] and not socket.assigns.map_all do
          degrees = Enum.flat_map(graph.edges, &[&1.source, &1.target]) |> Enum.frequencies()

          center =
            graph.nodes
            |> Enum.filter(&(&1.kind == "document"))
            |> Enum.max_by(&Map.get(degrees, &1.id, 0), fn -> nil end)

          if center, do: {center.id, Vault.graph(center.id)}, else: {nil, graph}
        else
          {socket.assigns.focus, graph}
        end
      else
        {nil, %{nodes: [], edges: [], total: 0, truncated: false}}
      end

    surrounding = Enum.reject(graph.nodes, &(&1.id == map_focus))

    positions =
      surrounding
      |> Enum.with_index()
      |> Map.new(fn {node, index} ->
        angle = 2 * :math.pi() * index / max(length(surrounding), 1)
        {node.id, %{x: 500 + 320 * :math.cos(angle), y: 330 + 245 * :math.sin(angle)}}
      end)

    positions =
      if map_focus, do: Map.put(positions, map_focus, %{x: 500, y: 330}), else: positions

    assign(socket,
      projects: projects,
      members: members,
      pages: pages,
      all_pages: all_pages,
      graph: graph,
      map_focus: map_focus,
      positions: positions,
      tasks: eligible,
      backlinks: if(page, do: Vault.backlinks(page.id), else: []),
      outbound: if(page, do: Vault.links(page.id), else: [])
    )
  end

  defp form_values(page),
    do: %{
      "title" => page.title,
      "body" => page.body,
      "folder" => Map.get(page.fields, "folder", ""),
      "aliases" => Enum.join(Map.get(page.fields, "aliases", []), ", "),
      "project_ids" => Vault.project_ids(page)
    }

  defp heading("pages"), do: "Vault"
  defp heading("skills"), do: "Skills"
  defp heading("agents"), do: "Agents"
  defp heading("members"), do: "Members"
  defp heading("map"), do: "Map"
  defp noun("skills"), do: "skill"
  defp noun("agents"), do: "agent profile"
  defp noun(_), do: "page"
  defp member_name(members, id), do: Enum.find(members, &(&1.id == id))
end
