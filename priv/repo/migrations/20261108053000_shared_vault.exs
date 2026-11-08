defmodule Meidan.Repo.Migrations.SharedVault do
  use Ecto.Migration

  def up do
    drop constraint(:records, :record_kind)

    create constraint(:records, :record_kind,
             check: "kind IN ('project','task','document','member','tag')"
           )

    execute "CREATE UNIQUE INDEX member_handles ON records (lower(fields->>'handle')) WHERE kind = 'member'"

    execute "CREATE UNIQUE INDEX project_tag_names ON records ((fields->>'project_id'), lower(title)) WHERE kind = 'tag'"

    execute "CREATE INDEX vault_text_search ON records USING gin (to_tsvector('simple', title || ' ' || body)) WHERE kind = 'document'"
  end

  def down do
    raise "This additive migration cannot be rolled back while member/tag records exist. Restore a verified backup instead."
  end
end
