defmodule MeidanWeb.VaultLiveTest do
  use MeidanWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  alias Meidan.{Accounts, Workspace, Vault}
  @owner %{id: "owner", name: "You", role: "owner"}
  setup %{conn: conn} do
    old = Application.fetch_env!(:meidan, :data_dir)
    dir = Path.join(System.tmp_dir!(), "meidan-vault-ui-#{Ecto.UUID.generate()}")
    Application.put_env(:meidan, :data_dir, dir)

    on_exit(fn ->
      Application.put_env(:meidan, :data_dir, old)
      File.rm_rf!(dir)
    end)

    %{conn: %{conn | host: "localhost"} |> init_test_session(Accounts.owner_session())}
  end

  defp make(kind, title, fields \\ %{}, body \\ "") do
    {:ok, record} =
      Workspace.create_record(
        %{"kind" => kind, "title" => title, "fields" => fields, "body" => body},
        @owner
      )

    record
  end

  test "vault is accessible without a project and is below Projects in the sidebar", %{conn: conn} do
    {:ok, view, html} = live(conn, "/vault")
    assert has_element?(view, ".page-heading h1", "Vault")
    assert has_element?(view, "#vault-nav")
    [_, after_projects] = String.split(html, "PROJECTS", parts: 2)
    assert after_projects =~ "VAULT"
    refute has_element?(view, ".page-heading p")
  end

  test "maps start locally and allow explicit focus changes", %{conn: conn} do
    target = make("document", "Guide")
    make("document", "Index", %{}, "[Guide](meidan://pages/#{target.id})")
    other = make("document", "Unrelated")
    {:ok, view, _} = live(conn, "/vault/map")
    assert has_element?(view, "#map-focus")
    assert has_element?(view, ".map-node[data-node-id='#{target.id}']")
    refute has_element?(view, ".map-node[data-node-id='#{other.id}']")
    view |> form("#map-focus-form", %{"map" => %{"focus" => other.id}}) |> render_change()
    assert has_element?(view, ".map-node[data-node-id='#{other.id}']")
    refute has_element?(view, ".map-node[data-node-id='#{target.id}']")
  end

  test "owner creates and reads a real shared page", %{conn: conn} do
    {:ok, view, _} = live(conn, "/vault")
    view |> element("#vault-new-page") |> render_click()

    view
    |> form("#vault-page-form", %{
      "page" => %{
        "title" => "Architecture",
        "body" => "# Architecture\n\nPostgreSQL is authoritative."
      }
    })
    |> render_submit()

    assert [%{title: "Architecture"}] = Vault.pages()
  end

  test "reader shows backlinks and a stable reference", %{conn: conn} do
    target = make("document", "Guide")
    source = make("document", "Index", %{}, "[Guide](meidan://pages/#{target.id})")
    {:ok, view, _} = live(conn, "/vault/#{target.id}")
    assert has_element?(view, "#vault-backlinks a[href='/vault/#{source.id}']", "Index")
    assert has_element?(view, "#page-reference[value='meidan://pages/#{target.id}']")
  end

  test "linked pages render both resolved and missing targets", %{conn: conn} do
    target = make("document", "Guide")
    missing = Ecto.UUID.generate()

    source =
      make(
        "document",
        "Index",
        %{},
        "[Guide](meidan://pages/#{target.id})\n\n[Missing](meidan://pages/#{missing})"
      )

    {:ok, view, _} = live(conn, "/vault/#{source.id}")
    assert has_element?(view, ".vault-relations a[href='/vault/#{target.id}']", "Guide")
    assert has_element?(view, ".broken-link", missing)
  end

  test "page editor retains unsaved text when another writer publishes", %{conn: conn} do
    doc = make("document", "Guide", %{}, "Original")
    {:ok, view, _} = live(conn, "/vault/#{doc.id}")
    view |> element("#vault-edit") |> render_click()

    view
    |> form("#vault-page-form", %{"page" => %{"body" => "Unsaved human writing"}})
    |> render_change()

    Workspace.update_record(doc.id, 1, %{"body" => "Other published writing"}, @owner)
    assert render(view) =~ "Unsaved human writing"

    view
    |> form("#vault-page-form", %{"page" => %{"body" => "Unsaved human writing"}})
    |> render_submit()

    assert render(view) =~ "Reload"
    assert Workspace.record!(doc.id).body == "Other published writing"
  end

  test "directory entries have stable handles but do not grant sign-in", %{conn: conn} do
    {:ok, view, _} = live(conn, "/vault?collection=members")

    view
    |> form("#member-form", %{"member" => %{"title" => "Ziyad", "handle" => "ziyad"}})
    |> render_submit()

    assert [%{id: id}] = Vault.members()
    assert {:ok, _} = Ecto.UUID.cast(id)
    assert render(view) =~ "do not grant sign-in"
  end

  test "task details save member responsibility and priority", %{conn: conn} do
    p = make("project", "Meidan")
    member = make("member", "Ziyad", %{"handle" => "ziyad"})
    task = make("task", "Build vault", %{"project_id" => p.id})
    {:ok, view, _} = live(conn, "/tasks/#{task.id}")

    view
    |> form("#task-detail-form", %{
      "task" => %{
        "title" => task.title,
        "body" => "Build the shared vault.",
        "owner_member_id" => member.id,
        "priority" => "high"
      }
    })
    |> render_submit()

    actual = Workspace.record!(task.id)
    assert actual.body == "Build the shared vault."
    assert actual.fields["owner_member_id"] == member.id
    assert actual.fields["priority"] == "high"
  end

  test "task links are explicit saved references and do not fetch external content", %{conn: conn} do
    p = make("project", "Meidan")
    task = make("task", "Build vault", %{"project_id" => p.id})
    doc = make("document", "Architecture")
    {:ok, view, _} = live(conn, "/tasks/#{task.id}")

    view
    |> form("#task-link-form", %{"link" => %{"target_id" => doc.id, "label" => "Design"}})
    |> render_submit()

    view |> form("#task-detail-form") |> render_submit()
    assert [%{"target_id" => id}] = Workspace.record!(task.id).fields["links"]
    assert id == doc.id
    assert has_element?(view, "#task-links a[href='/vault/#{doc.id}']", "Design")
  end

  test "pending link input survives unrelated workspace updates", %{conn: conn} do
    p = make("project", "Meidan")
    task = make("task", "Build", %{"project_id" => p.id})
    page = make("document", "Design")
    {:ok, view, _} = live(conn, "/tasks/#{task.id}")

    view
    |> form("#task-link-form", %{"link" => %{"target_id" => page.id, "label" => "Design"}})
    |> render_change()

    make("document", "Another page")
    assert has_element?(view, "#task-link-form option[value='#{page.id}'][selected]")
    view |> form("#task-link-form") |> render_submit()
    view |> form("#task-detail-form") |> render_submit()
    assert [%{"target_id" => id}] = Workspace.record!(task.id).fields["links"]
    assert id == page.id
  end

  test "task editor rejects stale saves without losing the human draft", %{conn: conn} do
    p = make("project", "Meidan")
    task = make("task", "Build vault", %{"project_id" => p.id})
    {:ok, view, _} = live(conn, "/tasks/#{task.id}")

    view
    |> form("#task-detail-form", %{"task" => %{"body" => "My unsaved draft"}})
    |> render_change()

    Workspace.update_record(task.id, 1, %{"body" => "Another writer"}, @owner)
    assert render(view) =~ "My unsaved draft"

    view
    |> form("#task-detail-form", %{"task" => %{"body" => "My unsaved draft"}})
    |> render_submit()

    assert render(view) =~ "Reload"
    assert Workspace.record!(task.id).body == "Another writer"
  end
end
