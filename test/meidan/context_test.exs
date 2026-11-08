defmodule Meidan.ContextTest do
  use Meidan.DataCase, async: false
  alias Meidan.{Accounts, Workspace}

  test "context credentials authenticate as readers and cannot propose" do
    assert {:ok, token} =
             Accounts.create_token("Context integration", Accounts.owner(), "context")

    assert %{role: "reader", id: id} = Accounts.authenticate(token.token)
    assert id == token.id

    assert {:error, %{code: :forbidden}} =
             Workspace.create_record(
               %{"kind" => "document", "title" => "No"},
               Accounts.authenticate(token.token)
             )

    assert {:error, %{code: :forbidden}} =
             Workspace.create_draft(
               Ecto.UUID.generate(),
               Ecto.UUID.generate(),
               "No",
               Accounts.authenticate(token.token)
             )

    Accounts.revoke_token(token.id, Accounts.owner())
    assert Accounts.authenticate(token.token) == nil
  end

  test "unknown credential access modes fail without creating a credential" do
    assert {:error, %{code: :invalid}} =
             Accounts.create_token("Unknown", Accounts.owner(), "admin")

    assert Accounts.list_tokens(Accounts.owner()) == []
  end
end
