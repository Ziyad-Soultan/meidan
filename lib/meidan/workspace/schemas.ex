defmodule Meidan.Workspace.Record do
  use Ecto.Schema
  @primary_key {:id, :binary_id, autogenerate: true}
  @derive {Jason.Encoder, except: [:__meta__]}
  schema "records" do
    field :kind, :string
    field :title, :string
    field :body, :string, default: ""
    field :fields, :map, default: %{}
    field :version, :integer, default: 1
    field :updated_by, :map
    field :effective_due_date, :string, virtual: true
    field :date_source, :string, virtual: true
    timestamps(type: :utc_datetime_usec)
  end
end

defmodule Meidan.Workspace.Revision do
  use Ecto.Schema
  @primary_key {:id, :binary_id, autogenerate: true}
  schema "revisions" do
    field :record_id, :binary_id
    field :version, :integer
    field :snapshot, :map
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end

defmodule Meidan.Workspace.Draft do
  use Ecto.Schema
  @primary_key {:id, :binary_id, autogenerate: true}
  @derive {Jason.Encoder, except: [:__meta__]}
  schema "drafts" do
    field :task_id, :binary_id
    field :target_id, :binary_id
    field :title, :string
    field :before, :string
    field :body, :string
    field :base_version, :integer
    field :version, :integer, default: 1
    field :context, :map
    field :digest, :string
    field :status, :string, default: "draft"
    field :checks, {:array, :map}, default: []
    field :approval, :map
    field :worktree, :map
    field :run_id, :binary_id
    field :created_by, :map
    field :published_version, :integer
    timestamps(type: :utc_datetime_usec)
  end
end

defmodule Meidan.Workspace.Event do
  use Ecto.Schema
  @derive {Jason.Encoder, except: [:__meta__]}
  schema "events" do
    field :entity_id, :binary_id
    field :kind, :string
    field :actor, :map
    field :details, :map
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
