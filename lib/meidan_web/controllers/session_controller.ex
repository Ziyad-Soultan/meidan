defmodule MeidanWeb.SessionController do
  use MeidanWeb, :controller
  alias Meidan.Accounts
  def new(conn, _), do: render(conn, :login, error: nil, page_title: "Owner access")

  def create(conn, params) do
    case Accounts.authenticate(params["token"]) do
      %{role: "owner"} ->
        conn
        |> configure_session(renew: true)
        |> put_session(:owner, true)
        |> put_session(:owner_stamp, Accounts.owner_stamp())
        |> redirect(to: "/")

      _ ->
        conn
        |> put_status(401)
        |> render(:login, error: "Token not accepted", page_title: "Owner access")
    end
  end

  def delete(conn, _),
    do: conn |> clear_session() |> configure_session(drop: true) |> redirect(to: "/login")
end
