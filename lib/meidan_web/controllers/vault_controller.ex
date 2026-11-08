defmodule MeidanWeb.VaultController do
  use MeidanWeb, :controller
  alias Meidan.{Vault, Workspace}
  action_fallback MeidanWeb.FallbackController

  def action(conn, _) do
    apply(__MODULE__, action_name(conn), [conn, conn.params])
  rescue
    e in Workspace.Error -> MeidanWeb.FallbackController.call(conn, {:error, e})
  end

  def export(conn, _) do
    {:ok, zip} = Vault.export_bundle()

    conn
    |> put_resp_content_type("application/zip", nil)
    |> put_resp_header("content-disposition", "attachment; filename=\"meidan-vault.zip\"")
    |> send_resp(200, zip)
  end

  def revision(conn, %{"id" => id, "version" => version}) do
    version =
      case Integer.parse(version) do
        {n, ""} when n > 0 -> n
        _ -> raise Workspace.Error, code: :invalid, message: "Select a positive revision."
      end

    page = Vault.page!(id)
    snapshot = Workspace.revision!(page.id, version)

    conn
    |> put_resp_content_type("text/plain")
    |> put_resp_header("x-meidan-revision", Integer.to_string(version))
    |> send_resp(200, snapshot["body"])
  end
end
