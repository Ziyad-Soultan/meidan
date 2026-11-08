defmodule MeidanWeb.ContextController do
  use MeidanWeb, :controller
  action_fallback MeidanWeb.FallbackController

  def action(conn, _) do
    operation =
      %{
        bootstrap: "context_bootstrap",
        catalog: "vault_catalog",
        search: "vault_search",
        read: "vault_read"
      }[action_name(conn)]

    json(conn, Meidan.AgentContext.call(operation, conn.params))
  rescue
    e in Meidan.Workspace.Error -> MeidanWeb.FallbackController.call(conn, {:error, e})
  end

  def bootstrap(conn, params),
    do: json(conn, Meidan.AgentContext.call("context_bootstrap", params))

  def catalog(conn, params), do: json(conn, Meidan.AgentContext.call("vault_catalog", params))
  def search(conn, params), do: json(conn, Meidan.AgentContext.call("vault_search", params))
  def read(conn, params), do: json(conn, Meidan.AgentContext.call("vault_read", params))
end
