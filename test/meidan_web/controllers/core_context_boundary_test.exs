defmodule Meidan.CoreContextBoundaryTest do
  use MeidanWeb.ConnCase, async: false
  alias Meidan.{Accounts, Workspace, AgentContext, Vault}

  test "context-only connections cannot read unpublished draft state", %{conn: conn} do
    {:ok, token} = Accounts.create_token("Context", Accounts.owner(), "context")

    conn =
      %{conn | host: "localhost"}
      |> put_req_header("authorization", "Bearer " <> token.token)
      |> get("/api/state")

    assert conn.status == 403
  end

  test "MCP can read a task by its stable record ID" do
    {:ok, p} =
      Workspace.create_record(%{"kind" => "project", "title" => "Meidan"}, Accounts.owner())

    {:ok, task} =
      Workspace.create_record(
        %{"kind" => "task", "title" => "Read task", "fields" => %{"project_id" => p.id}},
        Accounts.owner()
      )

    result = AgentContext.call("record_read", %{"id" => task.id})
    assert result["id"] == task.id
    assert result["fields"]["project_id"] == p.id
  end

  test "instruction reads require the explicit revision from the catalog" do
    body = "---\nname: exact-review\ndescription: Review an exact revision.\n---\nText"

    {:ok, sk} =
      Workspace.create_record(
        %{
          "kind" => "document",
          "title" => "Review",
          "body" => body,
          "fields" => %{"collection" => "skills"}
        },
        Accounts.owner()
      )

    assert_raise Workspace.Error, fn -> AgentContext.call("vault_read", %{"id" => sk.id}) end
  end

  test "context-only HTTP instruction reads require and honor the catalog revision" do
    owner = Accounts.owner()
    body = "---\nname: pinned-http\ndescription: Read exact instructions.\n---\nPublished one"

    {:ok, skill} =
      Workspace.create_record(
        %{
          "kind" => "document",
          "title" => "Pinned HTTP",
          "body" => body,
          "fields" => %{"collection" => "skills"}
        },
        owner
      )

    {:ok, token} = Accounts.create_token("HTTP reader", owner, "context")

    read = fn path ->
      build_conn()
      |> Map.put(:host, "localhost")
      |> put_req_header("authorization", "Bearer " <> token.token)
      |> get(path)
    end

    assert json_response(read.("/api/records/#{skill.id}"), 422)["error"]["code"] == "invalid"

    {:ok, _} =
      Workspace.update_record(skill.id, skill.version, %{"body" => body <> " updated"}, owner)

    pinned = json_response(read.("/api/records/#{skill.id}?version=1"), 200)
    assert pinned["body"] == body
    assert pinned["version"] == 1
  end

  test "context-only HTTP retains task reads but forbids unversioned file export" do
    owner = Accounts.owner()

    {:ok, project} =
      Workspace.create_record(%{"kind" => "project", "title" => "Reader project"}, owner)

    {:ok, task} =
      Workspace.create_record(
        %{"kind" => "task", "title" => "Reader task", "fields" => %{"project_id" => project.id}},
        owner
      )

    {:ok, token} = Accounts.create_token("HTTP reader", owner, "context")

    read = fn path ->
      build_conn()
      |> Map.put(:host, "localhost")
      |> put_req_header("authorization", "Bearer " <> token.token)
      |> get(path)
    end

    assert json_response(read.("/api/records/#{task.id}"), 200)["id"] == task.id
    assert read.("/api/records/#{task.id}/export").status == 403
  end

  test "aliases are useful search terms" do
    {:ok, doc} =
      Workspace.create_record(
        %{
          "kind" => "document",
          "title" => "New title",
          "fields" => %{"aliases" => ["Previous title"]}
        },
        Accounts.owner()
      )

    assert [%{id: id}] = Vault.pages(%{"q" => "Previous"})
    assert id == doc.id
  end
end
