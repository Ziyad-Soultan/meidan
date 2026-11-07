defmodule Meidan.Repo.Migrations.CreateWorkspace do
  use Ecto.Migration

  def change do
    create table(:records, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :kind, :string, null: false
      add :title, :string, null: false
      add :body, :text, null: false, default: ""
      add :fields, :map, null: false, default: %{}
      add :version, :integer, null: false, default: 1
      add :updated_by, :map, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:records, :positive_record_version, check: "version > 0")
    create constraint(:records, :record_kind, check: "kind IN ('project','task','document')")

    create table(:revisions, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :record_id, references(:records, type: :binary_id, on_delete: :delete_all), null: false
      add :version, :integer, null: false
      add :snapshot, :map, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:revisions, [:record_id, :version])

    create table(:drafts, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :task_id, references(:records, type: :binary_id), null: false
      add :target_id, references(:records, type: :binary_id), null: false
      add :title, :string, null: false
      add :before, :text, null: false
      add :body, :text, null: false
      add :base_version, :integer, null: false
      add :version, :integer, null: false, default: 1
      add :context, :map, null: false
      add :digest, :string, null: false
      add :status, :string, null: false, default: "draft"
      add :checks, {:array, :map}, null: false, default: []
      add :approval, :map
      add :worktree, :map, null: false
      add :run_id, :binary_id, null: false
      add :created_by, :map, null: false
      add :published_version, :integer
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:drafts, :draft_status,
             check: "status IN ('draft','approved','published','rejected')"
           )

    create constraint(:drafts, :positive_draft_version, check: "version > 0 AND base_version > 0")
    create index(:drafts, [:task_id])

    create table(:events) do
      add :entity_id, :binary_id, null: false
      add :kind, :string, null: false
      add :actor, :map, null: false
      add :details, :map, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:events, [:entity_id, :id])
  end
end
