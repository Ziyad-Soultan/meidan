defmodule MeidanWeb.WorkspaceComponents do
  use Phoenix.Component
  attr :projects, :list, required: true
  attr :selected_project, :any, default: nil
  attr :area, :string, default: "workspace"
  attr :tab, :string, default: "board"
  attr :collection, :string, default: "pages"
  attr :draft_count, :integer, default: 0
  attr :dirty, :boolean, default: false

  def sidebar(assigns) do
    ~H"""
    <aside class="sidebar">
      <a class="wordmark" href="/"><span class="brand-mark">m</span> meidan</a>
      <div class="workspace-label">
        <span class="workspace-avatar">W</span><div>Your workspace<small>Local preview</small></div>
      </div>
      <p class="nav-heading">WORKSPACE</p>
      <nav class="primary-nav" aria-label="Workspace views">
        <%= for {tab, label, icon} <- [{"board", "Board", "▥"}, {"calendar", "Calendar", "▦"}, {"documents", "Documents", "▤"}, {"reviews", "Reviews", "⇄"}, {"activity", "Activity", "◷"}] do %>
          <button
            :if={@area == "workspace"}
            id={"nav-#{tab}"}
            class={if @tab == tab, do: "active"}
            phx-click="tab"
            phx-value-tab={tab}
          ><span class="nav-icon">{icon}</span>{label}<span :if={tab == "reviews"} class="nav-count">{@draft_count}</span></button>
          <.link
            :if={@area != "workspace"}
            id={"nav-#{tab}"}
            class="nav-link"
            navigate={"/?view=#{tab}&project_id=#{@selected_project}"}
            data-confirm={if @dirty, do: "Discard unsaved changes?"}
          ><span class="nav-icon">{icon}</span>{label}</.link>
        <% end %>
      </nav>
      <div class="nav-heading-row">
        <p class="nav-heading">PROJECTS</p><button
          :if={@area == "workspace"}
          id="new-project-button"
          class="icon-button"
          aria-label="New project"
          phx-click="new_record"
          phx-value-kind="project"
        >+</button><.link
          :if={@area != "workspace"}
          class="icon-button"
          navigate="/?new=project"
          aria-label="New project"
          data-confirm={if @dirty, do: "Discard unsaved changes?"}
        >+</.link>
      </div>
      <div class="project-nav">
        <%= for project <- @projects do %>
          <button
            :if={@area == "workspace"}
            class={if project.id == @selected_project, do: "active"}
            phx-click="select_project"
            phx-value-id={project.id}
          ><span class="project-dot"></span>{project.title}</button>
          <.link
            :if={@area != "workspace"}
            class="nav-link"
            navigate={"/?project_id=#{project.id}"}
            data-confirm={if @dirty, do: "Discard unsaved changes?"}
          ><span class="project-dot"></span>{project.title}</.link>
        <% end %>
        <p :if={@projects == []} class="small muted">No projects</p>
      </div>
      <p class="nav-heading">VAULT</p>
      <nav id="vault-nav" class="primary-nav vault-nav" aria-label="Vault">
        <.link
          :for={
            {collection, label, path, icon} <- [
              {"pages", "Pages", "/vault", "▤"},
              {"skills", "Skills", "/vault?collection=skills", "◇"},
              {"agents", "Agents", "/vault?collection=agents", "⌘"},
              {"map", "Map", "/vault/map", "⌁"},
              {"members", "Members", "/vault?collection=members", "♙"}
            ]
          }
          id={"nav-vault-#{collection}"}
          class={["nav-link", (@area == "vault" and @collection == collection) && "active"]}
          navigate={path}
          data-confirm={if @dirty, do: "Discard unsaved changes?"}
        ><span class="nav-icon">{icon}</span>{label}</.link>
      </nav>
      <div class="sidebar-bottom">
        <button :if={@area == "workspace"} class="connect-button" phx-click="credentials"><span>⌘</span>
        Connect an agent <span>↗</span></button>
        <.link
          :if={@area != "workspace"}
          class="connect-button"
          navigate="/?connect=1"
          data-confirm={if @dirty, do: "Discard unsaved changes?"}
        ><span>⌘</span>Connect an agent <span>↗</span></.link>
        <p class="local-status"><span class="status-dot"></span> Local instance</p>
        <.form for={%{}} action="/logout">
          <button type="submit" class="signout">Sign out</button>
        </.form>
      </div>
    </aside>
    """
  end

  attr :flash, :map, required: true

  def notices(assigns) do
    ~H"""
    <div
      :for={{key, label} <- [{:info, "info"}, {:error, "error"}]}
      :if={Phoenix.Flash.get(@flash, key)}
      id={"#{label}-notice"}
      class={"notice #{label}"}
      role={if key == :error, do: "alert", else: "status"}
      phx-click="lv:clear-flash"
      phx-value-key={label}
    >
      {Phoenix.Flash.get(@flash, key)} <span>×</span>
    </div>
    """
  end
end
