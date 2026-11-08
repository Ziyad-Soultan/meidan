defmodule MeidanWeb.ContextTokenLiveTest do
  use MeidanWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  alias Meidan.Accounts

  test "owner can create an accurately labeled context-only connection", %{conn: conn} do
    conn = %{conn | host: "localhost"} |> init_test_session(Accounts.owner_session())
    {:ok, view, _} = live(conn, "/")
    view |> element(".connect-button") |> render_click()

    view
    |> form("#token-form", %{"credential" => %{"name" => "Shared catalog", "access" => "context"}})
    |> render_submit()

    assert [%{role: "reader", access: "context"}] = Accounts.list_tokens(Accounts.owner())
    assert render(view) =~ "Context only"
  end
end
