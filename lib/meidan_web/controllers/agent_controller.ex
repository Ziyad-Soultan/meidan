defmodule MeidanWeb.AgentController do
  use MeidanWeb, :controller
  alias Meidan.{Workspace, Accounts, AgentContext}
  alias Meidan.Workspace.Error

  action_fallback MeidanWeb.FallbackController

  def action(conn, _) do
    apply(__MODULE__, action_name(conn), [conn, conn.params])
  rescue
    error in Workspace.Error -> MeidanWeb.FallbackController.call(conn, {:error, error})
  end

  def health(conn, _) do
    case Ecto.Adapters.SQL.query(Meidan.Repo, "SELECT 1", []) do
      {:ok, _} -> json(conn, %{status: "ok"})
      _ -> conn |> put_status(503) |> json(%{status: "unavailable"})
    end
  end

  def state(conn, _), do: json(conn, Workspace.snapshot())

  def record(%{assigns: %{actor: %{role: "reader"}}} = conn, params),
    do: json(conn, AgentContext.call("record_read", params))

  def record(conn, %{"id" => id}), do: json(conn, Workspace.record!(id))

  def revision(conn, %{"id" => id, "version" => version}) do
    with {:ok, version} <- integer(version), do: json(conn, Workspace.revision!(id, version))
  end

  def export(conn, %{"id" => id}) do
    record = Workspace.record!(id)

    conn
    |> put_resp_content_type("text/markdown")
    |> put_resp_header("content-disposition", ~s(attachment; filename="#{record.id}.md"))
    |> send_resp(200, record.body)
  end

  def events(conn, params), do: json(conn, Workspace.history(params["entity_id"]))

  def create_record(conn, params),
    do:
      respond(
        conn,
        Workspace.create_record(Map.take(params, ~w(kind title body fields)), conn.assigns.actor),
        201
      )

  def update_record(conn, %{"id" => id} = params),
    do:
      respond(
        conn,
        Workspace.update_record(
          id,
          params["expected_version"],
          Map.take(params, ~w(title body fields)),
          conn.assigns.actor
        )
      )

  def create_draft(conn, params),
    do:
      respond(
        conn,
        Workspace.create_draft(
          params["task_id"],
          params["target_id"],
          params["body"],
          conn.assigns.actor
        ),
        201
      )

  def review(conn, %{"id" => id}), do: json(conn, Workspace.review!(id))

  def update_draft(conn, %{"id" => id} = params),
    do:
      respond(
        conn,
        Workspace.update_draft(id, params["expected_version"], params["body"], conn.assigns.actor)
      )

  def checks(conn, %{"id" => id} = p),
    do: respond(conn, Workspace.run_checks(id, p["expected_version"], conn.assigns.actor))

  def refresh(conn, %{"id" => id} = p),
    do: respond(conn, Workspace.refresh(id, p["expected_version"], conn.assigns.actor))

  def import_file(conn, %{"id" => id} = p),
    do: respond(conn, Workspace.import_worktree(id, p["expected_version"], conn.assigns.actor))

  def approve(conn, %{"id" => id} = p),
    do: respond(conn, Workspace.approve(id, p["expected_version"], conn.assigns.actor))

  def publish(conn, %{"id" => id} = p),
    do: respond(conn, Workspace.publish(id, p["expected_version"], conn.assigns.actor))

  def reject(conn, %{"id" => id} = p),
    do: respond(conn, Workspace.reject(id, p["expected_version"], conn.assigns.actor))

  def comment(conn, %{"id" => id} = p),
    do: respond(conn, Workspace.comment(id, p["text"], conn.assigns.actor), 201)

  def tokens(conn, _), do: respond_list(conn, Accounts.list_tokens(conn.assigns.actor))

  def create_token(conn, p),
    do:
      respond(
        conn,
        Accounts.create_token(p["name"], conn.assigns.actor, Map.get(p, "access", "propose")),
        201
      )

  def revoke_token(conn, %{"id" => id}),
    do: respond(conn, Accounts.revoke_token(id, conn.assigns.actor))

  defp respond(conn, result), do: respond(conn, result, 200)
  defp respond(conn, {:ok, value}, status), do: conn |> put_status(status) |> json(value)
  defp respond(_conn, {:error, _} = error, _status), do: error
  defp respond_list(_conn, {:error, _} = error), do: error
  defp respond_list(conn, value), do: json(conn, value)

  defp integer(value) do
    case Integer.parse(value) do
      {number, ""} when number > 0 -> {:ok, number}
      _ -> {:error, %Error{code: :invalid, message: "Invalid revision."}}
    end
  end
end
