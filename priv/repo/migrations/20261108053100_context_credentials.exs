defmodule Meidan.Repo.Migrations.ContextCredentials do
  use Ecto.Migration

  def change do
    alter table(:credentials) do
      add :access, :string, null: false, default: "propose"
    end

    create constraint(:credentials, :credential_access, check: "access IN ('propose','context')")
  end
end
