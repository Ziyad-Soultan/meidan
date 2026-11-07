defmodule MeidanWeb.WorkspaceLiveTest do
  use MeidanWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  alias Meidan.{Accounts, Workspace}
  @owner %{id: "owner", name: "You", role: "owner"}
  @agent %{id: "agent-a", name: "Codex", role: "agent"}

  setup %{conn: conn} do
    old = Application.fetch_env!(:meidan, :data_dir)
    dir = Path.join(System.tmp_dir!(), "meidan-live-#{Ecto.UUID.generate()}")
    Application.put_env(:meidan, :data_dir, dir)

    on_exit(fn ->
      Application.put_env(:meidan, :data_dir, old)
      File.rm_rf!(dir)
    end)

    conn = %{conn | host: "localhost"} |> init_test_session(Accounts.owner_session())
    %{conn: conn}
  end

  defp fixture do
    {:ok, data} = Workspace.seed_demo(@owner)
    data
  end

  defp open_draft(conn, body \\ "# A clearer launch\n\nJoin us on December 1.\n") do
    data = fixture()
    {:ok, draft} = Workspace.create_draft(data.task.id, data.document.id, body, @agent)
    {:ok, view, _} = live(conn, "/")
    view |> element("#nav-reviews") |> render_click()
    view |> element("#draft-#{draft.id}") |> render_click()
    {view, draft, data}
  end

  test "empty workspace requires an explicit action before adding sample content", %{conn: conn} do
    {:ok, view, html} = live(conn, "/")
    assert html =~ "No projects"
    assert Workspace.snapshot().records == []
    view |> element("#seed-demo") |> render_click()
    assert render(view) =~ "The next chapter"
    assert length(Workspace.snapshot().records) == 3
  end

  test "navigation uses plain headings without promotional subtitles", %{conn: conn} do
    fixture()
    {:ok, view, _} = live(conn, "/")

    for {tab, label} <- [
          {"board", "Board"},
          {"calendar", "Calendar"},
          {"documents", "Documents"},
          {"reviews", "Reviews"},
          {"activity", "Activity"}
        ] do
      view |> element("#nav-#{tab}") |> render_click()
      assert has_element?(view, ".page-heading h1", label)
      refute has_element?(view, ".page-heading p")
      refute render(view) =~ "The final say stays with you"
    end

    view |> element("#nav-reviews") |> render_click()
    assert has_element?(view, ".review-empty h2", "Select a draft")
    refute render(view) =~ "A second look changes everything"
    login = conn |> get("/login") |> html_response(200)
    refute login =~ "YOUR WORK, WITH A CLEARER VIEW"
    refute login =~ "A place for people and agents to work"
  end

  test "a human can create a real project without using demo content", %{conn: conn} do
    {:ok, view, _} = live(conn, "/")
    view |> element("#new-project-button") |> render_click()

    view
    |> form("#record-form", %{
      "record" => %{"title" => "My project", "launch_date" => "2026-12-10"}
    })
    |> render_submit()

    assert Enum.any?(Workspace.snapshot().records, &(&1.title == "My project"))
    assert render(view) =~ "My project"
  end

  test "date edits update board and calendar references", %{conn: conn} do
    fixture()
    {:ok, view, _} = live(conn, "/")

    view
    |> form("#project-form", %{"project" => %{"launch_date" => "2026-12-08"}})
    |> render_submit()

    assert has_element?(view, "#board [data-due='2026-12-08']")
    view |> element("#nav-calendar") |> render_click()
    assert has_element?(view, "#calendar [data-date='2026-12-08']")
  end

  test "calendar labels a task-specific date without calling it a project date", %{conn: conn} do
    data = fixture()

    assert {:ok, _} =
             Workspace.update_record(
               data.task.id,
               1,
               %{"fields" => %{"due_date" => "2026-12-03"}},
               @owner
             )

    {:ok, view, _} = live(conn, "/")
    view |> element("#nav-calendar") |> render_click()
    assert has_element?(view, "#calendar [data-date='2026-12-03'] .calendar-task", "Task date")
  end

  test "review offers split, unified, and rendered outcomes", %{conn: conn} do
    {view, _, _} = open_draft(conn)
    assert has_element?(view, "#split-diff")
    assert has_element?(view, "#split-diff mark")
    view |> element("#diff-unified") |> render_click()
    assert has_element?(view, "#unified-diff")
    view |> element("#diff-preview") |> render_click()
    assert has_element?(view, "#rendered-diff")
    assert render(view) =~ "A clearer launch"
  end

  test "imported HTML is displayed as text and never trusted as markup", %{conn: conn} do
    {view, _, _} = open_draft(conn, "<script>window.pwned=true</script>\n")
    view |> element("#diff-preview") |> render_click()
    html = render(view)
    assert html =~ "&lt;script&gt;"
    refute html =~ "<script>window.pwned"
  end

  test "source changes from another view make approval visibly unavailable", %{conn: conn} do
    {view, draft, data} = open_draft(conn)

    Workspace.update_record(
      data.project.id,
      1,
      %{"fields" => %{"launch_date" => "2026-12-08"}},
      @owner
    )

    assert render(view) =~ "Inputs changed"
    assert has_element?(view, "#approve-button[disabled]")
    assert Workspace.draft!(draft.id).context[data.project.id]["version"] == 1
    view |> element("#refresh-inputs") |> render_click()
    refute has_element?(view, "#stale-warning")
    assert Workspace.draft!(draft.id).context[data.project.id]["version"] == 2
  end

  test "checks, approval, and publication are distinct explicit actions", %{conn: conn} do
    {view, draft, data} = open_draft(conn)
    assert render(view) =~ "No checks run"
    view |> element("#checks-button") |> render_click()
    assert render(view) =~ "Git whitespace check"
    view |> element("#approve-button") |> render_click()
    assert Workspace.draft!(draft.id).status == "approved"
    assert Workspace.record!(data.document.id).version == 1
    view |> element("#publish-button") |> render_click()
    assert Workspace.draft!(draft.id).status == "published"
    assert Workspace.record!(data.document.id).version == 2
    assert render(view) =~ "No Git merge or deployment"
  end

  test "a newer external proposal cannot silently replace what a person is reviewing", %{
    conn: conn
  } do
    {view, draft, _} = open_draft(conn)
    Workspace.update_draft(draft.id, 1, "Entirely different proposal\n", @agent)
    assert render(view) =~ "A newer draft revision is available"
    assert has_element?(view, "#approve-button[disabled]")
    refute render(view) =~ "Entirely different proposal"
    view |> element("#load-new-revision") |> render_click()
    assert render(view) =~ "Entirely different proposal"
  end

  test "background updates preserve unsaved human edits and stale saves fail", %{conn: conn} do
    {view, draft, _} = open_draft(conn)

    view
    |> form("#proposal-form", %{"proposal" => %{"body" => "Unsaved human text"}})
    |> render_change()

    Workspace.update_draft(draft.id, 1, "Agent's newer proposal\n", @agent)
    assert render(view) =~ "Unsaved human text"

    view
    |> form("#proposal-form", %{"proposal" => %{"body" => "Unsaved human text"}})
    |> render_submit()

    assert render(view) =~ "Reload its current revision"
    assert Workspace.draft!(draft.id).body == "Agent's newer proposal\n"
  end

  test "source inspection shows the exact pinned revision", %{conn: conn} do
    {view, _, data} = open_draft(conn)

    Workspace.update_record(
      data.project.id,
      1,
      %{"fields" => %{"launch_date" => "2026-12-08"}},
      @owner
    )

    render(view)
    view |> element("#input-#{data.project.id}") |> render_click()
    assert has_element?(view, "#detail-panel")
    assert render(view) =~ "2026-12-01"
    assert render(view) =~ "Pinned revision 1"
  end

  test "review comments remain attached to the draft's trace", %{conn: conn} do
    {view, draft, _} = open_draft(conn)

    view
    |> form("#comment-form", %{"comment" => %{"text" => "Please keep the invitation short"}})
    |> render_submit()

    assert render(view) =~ "Please keep the invitation short"
    assert List.last(Workspace.history(draft.id)).actor["id"] == "owner"
  end
end
