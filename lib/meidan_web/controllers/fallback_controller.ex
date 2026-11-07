defmodule MeidanWeb.FallbackController do
  use MeidanWeb, :controller

  def call(conn, {:error, %{code: code, message: message}}) do
    status =
      case code do
        :forbidden -> 403
        :not_found -> 404
        :invalid -> 422
        _ -> 409
      end

    conn |> put_status(status) |> json(%{error: %{code: Atom.to_string(code), message: message}})
  end
end
