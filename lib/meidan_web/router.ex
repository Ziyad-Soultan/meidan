defmodule MeidanWeb.Router do
  use MeidanWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {MeidanWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :owner do
    plug MeidanWeb.Auth, :owner
  end

  pipeline :agent_api do
    plug :accepts, ["json"]
    plug MeidanWeb.Auth, :api
  end

  pipeline :context_mcp do
    plug MeidanWeb.Auth, :api
    plug :no_context_push_stream
    plug :strip_authorization
  end

  # This read-only server offers request/response tools, not server push.
  # MCP permits GET 405. Keeping replies on their POST avoids the SDK's GET-stream routing race.
  defp no_context_push_stream(%Plug.Conn{method: "GET"} = conn, _) do
    conn
    |> Plug.Conn.put_resp_header("allow", "POST, DELETE")
    |> Plug.Conn.send_resp(405, "Server push is not offered. Use MCP POST requests.")
    |> Plug.Conn.halt()
  end

  defp no_context_push_stream(conn, _), do: conn

  defp strip_authorization(conn, _), do: Plug.Conn.delete_req_header(conn, "authorization")

  scope "/mcp" do
    pipe_through :context_mcp
    forward "/", Hermes.Server.Transport.StreamableHTTP.Plug, server: Meidan.MCPServer
  end

  get "/health", MeidanWeb.AgentController, :health

  scope "/", MeidanWeb do
    pipe_through :browser
    get "/login", SessionController, :new
    post "/login", SessionController, :create
    post "/logout", SessionController, :delete
  end

  scope "/", MeidanWeb do
    pipe_through [:browser, :owner]
    get "/documents/:id/export", AgentController, :export
    get "/vault/export", VaultController, :export
    get "/vault/:id/revisions/:version", VaultController, :revision

    live_session :owner, on_mount: [{MeidanWeb.Auth, :owner}] do
      live "/", WorkspaceLive, :index
      live "/vault/map", VaultLive, :map
      live "/vault", VaultLive, :index
      live "/vault/:id", VaultLive, :show
      live "/tasks/:id", TaskLive, :show
    end
  end

  scope "/api", MeidanWeb do
    pipe_through :agent_api
    get "/state", AgentController, :state
    get "/context/bootstrap", ContextController, :bootstrap
    get "/context/catalog", ContextController, :catalog
    get "/context/search", ContextController, :search
    get "/context/pages/:id", ContextController, :read
    get "/events", AgentController, :events
    post "/records", AgentController, :create_record
    get "/records/:id", AgentController, :record
    patch "/records/:id", AgentController, :update_record
    get "/records/:id/revisions/:version", AgentController, :revision
    get "/records/:id/export", AgentController, :export
    post "/drafts", AgentController, :create_draft
    get "/drafts/:id", AgentController, :review
    patch "/drafts/:id", AgentController, :update_draft
    post "/drafts/:id/checks", AgentController, :checks
    post "/drafts/:id/refresh", AgentController, :refresh
    post "/drafts/:id/import", AgentController, :import_file
    post "/drafts/:id/approve", AgentController, :approve
    post "/drafts/:id/publish", AgentController, :publish
    post "/drafts/:id/reject", AgentController, :reject
    post "/drafts/:id/comments", AgentController, :comment
    get "/tokens", AgentController, :tokens
    post "/tokens", AgentController, :create_token
    delete "/tokens/:id", AgentController, :revoke_token
  end
end
