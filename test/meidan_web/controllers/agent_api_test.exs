defmodule MeidanWeb.AgentAPITest do
  use MeidanWeb.ConnCase, async: false
  alias Meidan.{Accounts, Workspace}
  @owner %{id: "owner", name: "You", role: "owner"}

  setup %{conn: conn} do
    old = Application.fetch_env!(:meidan, :data_dir)
    dir = Path.join(System.tmp_dir!(), "meidan-api-#{Ecto.UUID.generate()}")
    Application.put_env(:meidan, :data_dir, dir)

    on_exit(fn ->
      Application.put_env(:meidan, :data_dir, old)
      File.rm_rf!(dir)
    end)

    %{conn: %{conn | host: "localhost"}}
  end

  defp bearer(conn, token), do: put_req_header(conn, "authorization", "Bearer " <> token)
  defp owner_conn(conn), do: bearer(conn, "test-owner-token")

  defp fixture do
    {:ok, data} = Workspace.seed_demo(@owner)
    data
  end

  test "private workspace data requires a credential", %{conn: conn} do
    assert conn |> get("/api/state") |> json_response(401) == %{
             "error" => %{
               "code" => "unauthenticated",
               "message" => "A workspace credential is required."
             }
           }

    assert conn |> get("/health") |> json_response(200) == %{"status" => "ok"}
  end

  test "owner tokens authenticate and agent tokens are hashed and revocable", %{conn: conn} do
    assert %{role: "owner"} = Accounts.authenticate("test-owner-token")
    assert {:ok, credential} = Accounts.create_token("Claude Code", @owner)
    assert %{role: "agent", name: "Claude Code", id: id} = Accounts.authenticate(credential.token)
    assert id == credential.id
    assert conn |> bearer(credential.token) |> get("/api/state") |> json_response(200)
    assert {:ok, _} = Accounts.revoke_token(credential.id, @owner)
    assert Accounts.authenticate(credential.token) == nil
    assert conn |> bearer(credential.token) |> get("/api/state") |> json_response(401)
    listed = Accounts.list_tokens(@owner)
    refute Jason.encode!(listed) =~ credential.token
    refute Jason.encode!(listed) =~ "token_hash"
  end

  test "record revision conflicts are returned without overwriting state", %{conn: conn} do
    %{project: project} = fixture()
    body = %{"expected_version" => 1, "fields" => %{"launch_date" => "2026-12-08"}}
    assert conn |> owner_conn() |> patch("/api/records/#{project.id}", body) |> json_response(200)

    failed =
      conn |> owner_conn() |> patch("/api/records/#{project.id}", body) |> json_response(409)

    assert failed["error"]["code"] == "conflict"
    assert Workspace.record!(project.id).version == 2
  end

  test "an agent can read context and propose edits but cannot approve or publish", %{conn: conn} do
    %{task: task, document: doc} = fixture()
    {:ok, credential} = Accounts.create_token("Codex", @owner)

    params = %{
      "task_id" => task.id,
      "target_id" => doc.id,
      "body" => "# A clearer launch\n",
      "actor" => "pretend-owner"
    }

    created =
      conn |> bearer(credential.token) |> post("/api/drafts", params) |> json_response(201)

    id = created["id"]
    assert created["created_by"]["id"] == credential.id
    assert conn |> bearer(credential.token) |> get("/api/drafts/#{id}") |> json_response(200)

    assert conn
           |> bearer(credential.token)
           |> post("/api/drafts/#{id}/checks", %{"expected_version" => 1})
           |> json_response(200)

    version = Workspace.draft!(id).version

    denied =
      conn
      |> bearer(credential.token)
      |> post("/api/drafts/#{id}/approve", %{"expected_version" => version})
      |> json_response(403)

    assert denied["error"]["code"] == "forbidden"

    assert conn
           |> bearer(credential.token)
           |> post("/api/drafts/#{id}/publish", %{"expected_version" => version})
           |> json_response(403)

    assert conn
           |> bearer(credential.token)
           |> patch("/api/records/#{doc.id}", %{
             "expected_version" => 1,
             "body" => "Direct overwrite"
           })
           |> json_response(403)
  end

  test "HTTP approval and publication preserve the provenance chain", %{conn: conn} do
    %{task: task, document: doc} = fixture()

    draft =
      conn
      |> owner_conn()
      |> post("/api/drafts", %{
        "task_id" => task.id,
        "target_id" => doc.id,
        "body" => "Published proposal\n"
      })
      |> json_response(201)

    id = draft["id"]

    checked =
      conn
      |> owner_conn()
      |> post("/api/drafts/#{id}/checks", %{"expected_version" => 1})
      |> json_response(200)

    approved =
      conn
      |> owner_conn()
      |> post("/api/drafts/#{id}/approve", %{"expected_version" => checked["version"]})
      |> json_response(200)

    published =
      conn
      |> owner_conn()
      |> post("/api/drafts/#{id}/publish", %{"expected_version" => approved["version"]})
      |> json_response(200)

    assert published["status"] == "published"
    events = conn |> owner_conn() |> get("/api/events?entity_id=#{id}") |> json_response(200)
    assert Enum.any?(events, &(&1["kind"] == "draft.published"))
    old = conn |> owner_conn() |> get("/api/records/#{doc.id}/revisions/1") |> json_response(200)
    assert old["body"] == doc.body
    exported = conn |> owner_conn() |> get("/api/records/#{doc.id}/export")
    assert response(exported, 200) == "Published proposal\n"
    assert get_resp_header(exported, "content-type") |> hd() =~ "text/markdown"
  end

  test "bad identifiers and missing expected revisions are controlled errors", %{conn: conn} do
    %{document: doc} = fixture()
    assert conn |> owner_conn() |> get("/api/drafts/not-a-uuid") |> json_response(404)

    assert conn
           |> owner_conn()
           |> patch("/api/records/#{doc.id}", %{"body" => "Oops"})
           |> json_response(422)

    assert conn
           |> owner_conn()
           |> post("/api/records", %{
             "kind" => "project",
             "title" => "Bad",
             "fields" => %{"launch_date" => 99}
           })
           |> json_response(422)
  end

  test "malformed history identifiers return a controlled not-found response", %{conn: conn} do
    assert conn |> owner_conn() |> get("/api/events?entity_id=not-a-uuid") |> json_response(404)
  end

  test "the browser can download a document using its owner session", %{conn: conn} do
    %{document: doc} = fixture()
    assert conn |> get("/documents/#{doc.id}/export") |> redirected_to() == "/login"

    downloaded =
      conn |> init_test_session(Accounts.owner_session()) |> get("/documents/#{doc.id}/export")

    assert response(downloaded, 200) == doc.body

    assert get_resp_header(downloaded, "content-disposition") == [
             ~s(attachment; filename="#{doc.id}.md")
           ]
  end

  test "host rebinding and cross-origin requests are rejected", %{conn: conn} do
    evil_host = %{conn | host: "attacker.example"}
    assert evil_host |> get("/health") |> response(400)

    assert conn
           |> owner_conn()
           |> put_req_header("origin", "https://attacker.example")
           |> get("/api/state")
           |> response(403)
  end

  test "the browser requires owner sign-in", %{conn: conn} do
    assert conn |> get("/") |> redirected_to() == "/login"
    assert conn |> get("/login") |> html_response(200) =~ "Owner access"
    logged_in = conn |> post("/login", %{"token" => "test-owner-token"})
    assert redirected_to(logged_in) == "/"
    assert get_session(logged_in, :owner) == true
    failed = conn |> post("/login", %{"token" => "not-the-owner-token"})
    assert html_response(failed, 401) =~ "Token not accepted"
  end
end
