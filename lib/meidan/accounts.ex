defmodule Meidan.Accounts do
  @moduledoc "One local owner and revocable, propose-only agent credentials."
  import Ecto.Query
  alias Meidan.{Repo, Worktrees}
  alias Meidan.Workspace.{Error, Event}

  defmodule Credential do
    use Ecto.Schema
    @primary_key {:id, :binary_id, autogenerate: true}
    schema "credentials" do
      field :name, :string
      field :access, :string, default: "propose"
      field :token_hash, :binary
      field :revoked_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end
  end

  def owner, do: %{id: "owner", name: "You", role: "owner"}
  def owner_stamp, do: Worktrees.sha(Application.fetch_env!(:meidan, :owner_token))
  def owner_session, do: %{"owner" => true, "owner_stamp" => owner_stamp()}

  def valid_session?(session),
    do: session["owner"] == true and session["owner_stamp"] == owner_stamp()

  def authenticate(token) when is_binary(token) and byte_size(token) <= 200 do
    hash = :crypto.hash(:sha256, token)
    expected = :crypto.hash(:sha256, Application.fetch_env!(:meidan, :owner_token))

    if Plug.Crypto.secure_compare(hash, expected) do
      owner()
    else
      case Repo.one(from c in Credential, where: c.token_hash == ^hash and is_nil(c.revoked_at)) do
        nil ->
          nil

        credential ->
          %{
            id: credential.id,
            name: credential.name,
            role: if(credential.access == "context", do: "reader", else: "agent")
          }
      end
    end
  end

  def authenticate(_), do: nil

  def create_token(name, actor, access \\ "propose") do
    with :ok <- owner_only(actor) do
      if access in ~w(propose context) and is_binary(name) and String.trim(name) != "" and
           String.length(name) <= 100 do
        token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

        result =
          Repo.transaction(fn ->
            credential =
              Repo.insert!(%Credential{
                name: name,
                access: access,
                token_hash: :crypto.hash(:sha256, token)
              })

            audit(credential, "credential.created")

            %{
              id: credential.id,
              name: name,
              role: if(access == "context", do: "reader", else: "agent"),
              access: access,
              token: token
            }
          end)

        broadcast(result)
      else
        {:error,
         %Error{code: :invalid, message: "Credential name must contain 1 to 100 characters."}}
      end
    end
  end

  def revoke_token(id, actor) do
    with :ok <- owner_only(actor), {:ok, _} <- Ecto.UUID.cast(id) do
      case Repo.get(Credential, id) do
        nil ->
          {:error, %Error{code: :not_found, message: "Credential not found."}}

        credential ->
          result =
            Repo.transaction(fn ->
              updated =
                credential
                |> Ecto.Changeset.change(revoked_at: DateTime.utc_now())
                |> Repo.update!()

              audit(updated, "credential.revoked")
              public(updated)
            end)

          broadcast(result)
      end
    else
      :error -> {:error, %Error{code: :not_found, message: "Credential not found."}}
      other -> other
    end
  end

  def list_tokens(actor) do
    case owner_only(actor) do
      :ok ->
        Repo.all(from c in Credential, order_by: [desc: c.inserted_at]) |> Enum.map(&public/1)

      error ->
        error
    end
  end

  defp owner_only(%{role: "owner"}), do: :ok

  defp owner_only(_),
    do: {:error, %Error{code: :forbidden, message: "Only the owner can manage credentials."}}

  defp public(c),
    do: %{
      id: c.id,
      name: c.name,
      role: if(c.access == "context", do: "reader", else: "agent"),
      access: c.access,
      inserted_at: c.inserted_at,
      revoked_at: c.revoked_at
    }

  defp audit(c, kind),
    do:
      Repo.insert!(%Event{
        entity_id: c.id,
        kind: kind,
        actor: %{"id" => "owner", "name" => "You", "role" => "owner"},
        details: %{
          "name" => c.name,
          "role" => if(c.access == "context", do: "reader", else: "agent"),
          "access" => c.access
        }
      })

  defp broadcast({:ok, _} = result) do
    Phoenix.PubSub.broadcast(Meidan.PubSub, "workspace", :workspace_changed)
    result
  end

  defp broadcast(result), do: result
end
