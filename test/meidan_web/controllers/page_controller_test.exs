defmodule MeidanWeb.PageControllerTest do
  use MeidanWeb.ConnCase

  test "the landing page never exposes the workspace before sign-in", %{conn: conn} do
    conn = get(%{conn | host: "localhost"}, ~p"/")
    assert redirected_to(conn) == "/login"
  end
end
