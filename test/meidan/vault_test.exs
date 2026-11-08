defmodule Meidan.VaultTest do
  use Meidan.DataCase, async: false
  alias Meidan.{Workspace, Vault, Accounts}
  @owner %{id: "owner", name: "You", role: "owner"}
  @agent %{id: "agent-a", name: "Astro", role: "agent"}

  setup do
    old = Application.fetch_env!(:meidan, :data_dir)
    dir = Path.join(System.tmp_dir!(), "meidan-vault-#{Ecto.UUID.generate()}")
    Application.put_env(:meidan, :data_dir, dir)

    on_exit(fn ->
      Application.put_env(:meidan, :data_dir, old)
      File.rm_rf!(dir)
    end)

    :ok
  end

  defp record(kind, title, fields \\ %{}, body \\ "") do
    {:ok, value} =
      Workspace.create_record(
        %{"kind" => kind, "title" => title, "fields" => fields, "body" => body},
        @owner
      )

    value
  end

  defp page(title, body \\ "", fields \\ %{}), do: record("document", title, fields, body)

  defp skill,
    do:
      page(
        "Code review",
        "---\nname: code-review\ndescription: Review a proposed change against its task and pinned inputs.\n---\n\n# Review\n\nRead the exact proposal before commenting.\n",
        %{"collection" => "skills"}
      )

  test "a vault page exists without a project and can reference several projects" do
    a = record("project", "A")
    b = record("project", "B")
    doc = page("Shared guide", "# Guide", %{"project_ids" => [a.id, b.id]})
    assert Vault.page!(doc.id).id == doc.id
    assert Enum.any?(Vault.pages(%{"project_id" => a.id}), &(&1.id == doc.id))
    assert Enum.any?(Vault.pages(%{"project_id" => b.id}), &(&1.id == doc.id))
  end

  test "existing project documents appear in the vault without being copied" do
    project = record("project", "A")
    doc = page("Existing", "# Existing", %{"project_id" => project.id})
    assert Enum.map(Vault.pages(), & &1.id) == [doc.id]
    assert Workspace.revision!(doc.id, 1)["fields"]["project_id"] == project.id
  end

  test "unknown collections and non-project project links fail" do
    doc = page("Guide")

    assert {:error, %{code: :invalid}} =
             Workspace.create_record(
               %{
                 "kind" => "document",
                 "title" => "Bad",
                 "fields" => %{"collection" => "secrets"}
               },
               @owner
             )

    assert {:error, %{code: :invalid}} =
             Workspace.update_record(
               doc.id,
               1,
               %{"fields" => %{"project_ids" => [doc.id]}},
               @owner
             )
  end

  test "links and backlinks retain record identities after a rename" do
    target = page("Old title")
    source = page("Index", "See [guide](meidan://pages/#{target.id}).")
    assert [link] = Vault.links(source.id)
    assert link.target.id == target.id
    assert Enum.any?(Vault.backlinks(target.id), &(&1.source.id == source.id))
    assert {:ok, _} = Workspace.update_record(target.id, 1, %{"title" => "New title"}, @owner)
    assert hd(Vault.links(source.id)).target.title == "New title"
    assert Vault.page!(source.id).body =~ target.id
  end

  test "link extraction ignores fenced code and exposes broken internal links" do
    target = page("Target")
    missing = Ecto.UUID.generate()

    source =
      page(
        "Guide",
        "```md\n[fake](meidan://pages/#{target.id})\n```\n\n[missing](meidan://pages/#{missing})"
      )

    assert [link] = Vault.links(source.id)
    assert link.target == nil
    assert link.target_id == missing
    assert Vault.backlinks(target.id) == []
  end

  test "Markdown escapes HTML and unsafe links and does not load remote images" do
    html =
      Vault.render(
        "<script>bad()</script>\n\n[bad](javascript:alert)\n\n![x](https://example.com/track.png)"
      )
      |> Phoenix.HTML.safe_to_string()

    refute html =~ "<script>"
    refute html =~ "href=\"javascript:"
    refute html =~ "<img"
    assert html =~ "&lt;script&gt;"
  end

  test "invalid instruction proposals fail server checks before approval" do
    sk = skill()
    project = record("project", "A")
    task = record("task", "Revise skill", %{"project_id" => project.id})

    {:ok, draft} =
      Workspace.create_draft(
        task.id,
        sk.id,
        String.replace(sk.body, "name: code-review", "name: INVALID"),
        @agent
      )

    {:ok, checked} = Workspace.run_checks(draft.id, draft.version, @agent)

    assert Enum.any?(checked.checks, fn c ->
             c["name"] == "Definition metadata" and not c["passed"]
           end)

    assert {:error, %{code: :checks_required}} =
             Workspace.approve(draft.id, checked.version, @owner)
  end

  test "skill metadata comes from SKILL.md and drafts do not enter the catalog" do
    sk = skill()
    assert [%{id: id, name: "code-review"}] = Vault.catalog().skills
    assert id == sk.id
    project = record("project", "A")
    task = record("task", "Improve review", %{"project_id" => project.id})

    assert {:ok, draft} =
             Workspace.create_draft(
               task.id,
               sk.id,
               String.replace(sk.body, "Read the exact", "Inspect the exact"),
               @agent
             )

    assert Vault.page!(sk.id).body == sk.body
    assert Vault.definition!(sk.id, 1).body == sk.body
    assert Workspace.draft!(draft.id).status == "draft"
  end

  test "invalid skill identifiers are rejected rather than repaired" do
    assert {:error, %{code: :invalid}} =
             Workspace.create_record(
               %{
                 "kind" => "document",
                 "title" => "Bad",
                 "body" => "---\nname: Bad Name\ndescription: Example\n---\nText",
                 "fields" => %{"collection" => "skills"}
               },
               @owner
             )
  end

  test "an agent profile references shared skill IDs without duplicating their body" do
    sk = skill()

    profile =
      page(
        "Reviewer",
        "---\nname: reviewer\ndescription: Review Meidan proposals.\nskills:\n  - #{sk.id}\n---\n\nReview outcomes; do not approve or publish.\n",
        %{"collection" => "agents"}
      )

    assert [%{id: id, skill_ids: ids}] = Vault.catalog().agents
    assert id == profile.id
    assert ids == [sk.id]
    refute profile.body =~ "Read the exact proposal"
  end

  test "members have stable IDs and tags are unique within their own project" do
    person = record("member", "Ziyad", %{"handle" => "ziyad"})
    assert {:ok, _} = Ecto.UUID.cast(person.id)
    a = record("project", "A")
    b = record("project", "B")
    tag = record("tag", "frontend", %{"project_id" => a.id, "color" => "#dce9de"})
    other = record("tag", "frontend", %{"project_id" => b.id})
    refute tag.id == other.id

    assert {:error, %{code: :conflict}} =
             Workspace.create_record(
               %{"kind" => "tag", "title" => "FRONTEND", "fields" => %{"project_id" => a.id}},
               @owner
             )
  end

  test "task owner and project tags use IDs and reject unrelated records" do
    p = record("project", "A")
    other = record("project", "B")
    person = record("member", "Ziyad", %{"handle" => "ziyad"})
    tag = record("tag", "review", %{"project_id" => p.id})
    wrong = record("tag", "review", %{"project_id" => other.id})

    task =
      record("task", "Review", %{
        "project_id" => p.id,
        "owner_member_id" => person.id,
        "priority" => "high",
        "tag_ids" => [tag.id]
      })

    assert task.fields["owner_member_id"] == person.id

    assert {:error, %{code: :invalid}} =
             Workspace.update_record(
               task.id,
               1,
               %{"fields" => %{"tag_ids" => [wrong.id]}},
               @owner
             )

    assert {:error, %{code: :invalid}} =
             Workspace.update_record(
               task.id,
               1,
               %{"fields" => %{"owner_member_id" => p.id}},
               @owner
             )
  end

  test "task links allow canonical pages and HTTPS bookmarks but not unsafe schemes" do
    p = record("project", "A")
    guide = page("Shared guide")

    links = [
      %{"id" => Ecto.UUID.generate(), "target_id" => guide.id},
      %{
        "id" => Ecto.UUID.generate(),
        "label" => "Repository",
        "url" => "https://example.com/repo"
      }
    ]

    task = record("task", "Implement", %{"project_id" => p.id, "links" => links})
    assert length(task.fields["links"]) == 2

    assert {:error, %{code: :invalid}} =
             Workspace.update_record(
               task.id,
               1,
               %{
                 "fields" => %{
                   "links" => [%{"id" => Ecto.UUID.generate(), "url" => "javascript:alert(1)"}]
                 }
               },
               @owner
             )

    assert Enum.any?(Vault.backlinks(guide.id), &(&1.source.id == task.id))
  end

  test "direct linked pages are pinned in draft inputs" do
    p = record("project", "A")
    guide = page("Requirements", "Use linked dates.")

    task =
      record("task", "Write", %{
        "project_id" => p.id,
        "links" => [%{"id" => Ecto.UUID.generate(), "target_id" => guide.id}]
      })

    target = page("Result")
    {:ok, draft} = Workspace.create_draft(task.id, target.id, "Proposed", @agent)
    assert draft.context[guide.id]["version"] == 1
    Workspace.update_record(guide.id, 1, %{"body" => "Revised requirements"}, @owner)
    assert Enum.any?(Workspace.review!(draft.id).stale_inputs, &(&1["id"] == guide.id))
  end

  test "task comments store mentioned member IDs without granting authentication" do
    p = record("project", "A")
    task = record("task", "Review", %{"project_id" => p.id})
    member = record("member", "Ziyad", %{"handle" => "ziyad"})

    assert {:ok, event} =
             Workspace.task_comment(task.id, "Please review this", [member.id], @owner)

    assert event.details["mention_ids"] == [member.id]
    assert Accounts.authenticate(member.id) == nil
  end

  test "text search only searches current published pages" do
    page("Architecture", "Phoenix and PostgreSQL")
    page("Unrelated", "Calendar")
    assert [%{title: "Architecture"}] = Vault.pages(%{"q" => "PostgreSQL"})
  end

  test "portable bundle rewrites stable references to exported Markdown paths" do
    target = page("Target", "# Target")
    source = page("Index", "[Target](meidan://pages/#{target.id})")
    {:ok, zip} = Vault.export_bundle()
    {:ok, files} = :zip.extract(zip, [:memory])
    files = Map.new(files, fn {path, body} -> {to_string(path), body} end)
    assert files["pages/#{source.id}.md"] =~ "#{target.id}.md"
    refute files["pages/#{source.id}.md"] =~ "meidan://"
    assert files["manifest.json"] =~ target.id
  end
end
