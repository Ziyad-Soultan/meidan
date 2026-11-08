defmodule Meidan.AgentContextTest do
  use Meidan.DataCase, async: false
  alias Meidan.{AgentContext, Accounts, Workspace}

  test "the context catalog contains only canonical definitions and supports revision reads" do
    body = "---\nname: review\ndescription: Review a proposal.\n---\n\nRead the linked task.\n"

    {:ok, page} =
      Workspace.create_record(
        %{
          "kind" => "document",
          "title" => "Review",
          "body" => body,
          "fields" => %{"collection" => "skills"}
        },
        Accounts.owner()
      )

    manifest = AgentContext.call("context_bootstrap", %{})
    assert Enum.any?(manifest.skills, &(&1.id == page.id and &1.version == 1))
    result = AgentContext.call("vault_read", %{"id" => page.id, "version" => 1, "limit" => 8})
    assert result.body == String.slice(body, 0, 8)
    assert result.has_more
    assert result.next_offset == 8
    assert result.version == 1
  end

  test "context dispatch never accepts write operations" do
    assert_raise Workspace.Error, fn -> AgentContext.call("publish", %{}) end
  end

  test "page search reports exact pagination totals" do
    for title <- ["First", "Second", "Third"],
        do: Workspace.create_record(%{"kind" => "document", "title" => title}, Accounts.owner())

    result = AgentContext.call("vault_search", %{"q" => "", "limit" => 2})
    assert result.total == 3
    assert length(result.pages) == 2
    assert result.has_more
    assert result.next_offset == 2
  end
end
