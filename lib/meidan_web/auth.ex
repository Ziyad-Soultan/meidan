defmodule MeidanWeb.Auth do
  import Plug.Conn
  import Phoenix.Controller
  alias Meidan.Accounts

  def init(options), do: options

  def call(conn, :host) do
    cond do
      conn.host not in ["localhost", "127.0.0.1"] ->
        conn |> send_resp(400, "Unrecognized host") |> halt()

      not allowed_origin?(conn) ->
        conn |> send_resp(403, "Cross-origin request denied") |> halt()

      true ->
        conn
    end
  end

  def call(conn, :api) do
    token =
      case get_req_header(conn, "authorization") do
        ["Bearer " <> token] -> token
        _ -> nil
      end

    case Accounts.authenticate(token) do
      nil ->
        conn
        |> put_status(401)
        |> json(%{
          error: %{code: "unauthenticated", message: "A workspace credential is required."}
        })
        |> halt()

      %{role: "reader"} = actor ->
        if context_route?(conn) do
          assign(conn, :actor, actor)
        else
          conn
          |> put_status(403)
          |> json(%{
            error: %{
              code: "forbidden",
              message: "Context-only credentials can read published context only."
            }
          })
          |> halt()
        end

      actor ->
        assign(conn, :actor, actor)
    end
  end

  def call(conn, :owner) do
    if Accounts.valid_session?(get_session(conn)) do
      assign(conn, :actor, Accounts.owner())
    else
      conn |> redirect(to: "/login") |> halt()
    end
  end

  def on_mount(:owner, _params, session, socket) do
    if Accounts.valid_session?(session) do
      {:cont, Phoenix.Component.assign(socket, :actor, Accounts.owner())}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
    end
  end

  defp context_route?(%{path_info: ["mcp" | _], method: method}),
    do: method in ~w(GET HEAD POST DELETE)

  defp context_route?(%{path_info: ["api", "context" | _], method: method}),
    do: method in ~w(GET HEAD)

  defp context_route?(%{path_info: ["api", "records", _id], method: method}),
    do: method in ~w(GET HEAD)

  defp context_route?(%{
         path_info: ["api", "records", _id, "revisions", _version],
         method: method
       }),
       do: method in ~w(GET HEAD)

  defp context_route?(_), do: false

  defp allowed_origin?(conn) do
    case get_req_header(conn, "origin") do
      [] ->
        true

      [origin] ->
        uri = URI.parse(origin)
        uri.scheme in ["http", "https"] and uri.host == conn.host and uri.port == conn.port

      _ ->
        false
    end
  end
end
