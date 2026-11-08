defmodule MeidanWeb.VaultControllerTest do
  use MeidanWeb.ConnCase, async: false
  alias Meidan.{Accounts, Workspace}

  setup %{conn: conn},
    do: %{conn: %{conn | host: "localhost"} |> init_test_session(Accounts.owner_session())}

  test "vault bundle is downloadable without exporting drafts", %{conn: conn} do
    {:ok, page} =
      Workspace.create_record(
        %{"kind" => "document", "title" => "Guide", "body" => "# Guide"},
        Accounts.owner()
      )

    response = get(conn, "/vault/export")
    assert response.status == 200
    assert get_resp_header(response, "content-type") == ["application/zip"]
    assert {:ok, files} = :zip.extract(response.resp_body, [:memory])

    assert Enum.any?(files, fn {path, body} ->
             to_string(path) == "pages/#{page.id}.md" and body == "# Guide"
           end)
  end

  test "historical page source is the specified immutable revision", %{conn: conn} do
    {:ok, page} =
      Workspace.create_record(
        %{"kind" => "document", "title" => "Guide", "body" => "Original"},
        Accounts.owner()
      )

    Workspace.update_record(page.id, 1, %{"body" => "New"}, Accounts.owner())
    response = get(conn, "/vault/#{page.id}/revisions/1")
    assert response.status == 200
    assert response.resp_body == "Original"
  end

  test "anonymous browsers cannot download the vault" do
    conn = build_conn() |> Map.put(:host, "localhost") |> get("/vault/export")
    assert redirected_to(conn) == "/login"
  end
end
