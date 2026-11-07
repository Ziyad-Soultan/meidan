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

    live_session :owner, on_mount: [{MeidanWeb.Auth, :owner}] do
      live "/", WorkspaceLive, :index
    end
  end

  scope "/api", MeidanWeb do
    pipe_through :agent_api
    get "/state", AgentController, :state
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
