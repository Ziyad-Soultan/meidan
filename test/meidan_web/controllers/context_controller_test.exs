defmodule MeidanWeb.ContextControllerTest do
  use MeidanWeb.ConnCase, async: false
  alias Meidan.Accounts

  test "context reads require authentication", %{conn: conn} do
    conn = %{conn | host: "localhost"} |> get("/api/context/bootstrap")
    assert conn.status == 401
  end

  test "context-only credential can read the catalog", %{conn: conn} do
    {:ok, token} = Accounts.create_token("Reader", Accounts.owner(), "context")

    conn =
      %{conn | host: "localhost"}
      |> put_req_header("authorization", "Bearer " <> token.token)
      |> get("/api/context/bootstrap")

    assert json_response(conn, 200)["schema_version"] == 1
  end

  test "read-only MCP does not offer a GET push stream", %{conn: conn} do
    {:ok, token} = Accounts.create_token("Reader", Accounts.owner(), "context")

    conn =
      %{conn | host: "localhost"}
      |> put_req_header("authorization", "Bearer " <> token.token)
      |> put_req_header("accept", "text/event-stream")
      |> get("/mcp")

    assert conn.status == 405
    assert get_resp_header(conn, "allow") == ["POST, DELETE"]
  end

  test "MCP transport also rejects anonymous calls", %{conn: conn} do
    conn =
      %{conn | host: "localhost"}
      |> put_req_header("accept", "application/json, text/event-stream")
      |> post("/mcp", %{"jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => %{}})

    assert conn.status == 401
  end
end
