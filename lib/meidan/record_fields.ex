defmodule Meidan.RecordFields do
  @moduledoc false
  import Ecto.Query
  alias Meidan.{Repo, Workspace, Vault}
  alias Meidan.Workspace.Record

  def validate!(%Record{kind: "document"} = r) do
    unless Map.get(r.fields, "collection", "pages") in ~w(pages skills agents),
      do: invalid!("Unknown vault collection.")

    project_ids = list!(Map.get(r.fields, "project_ids", []), 100)
    Enum.each(project_ids, &reference!(&1, ["project"]))
    Enum.each(list!(Map.get(r.fields, "aliases", []), 20), &text!(&1, 200))
    folder = Map.get(r.fields, "folder", "")

    unless is_binary(folder) and byte_size(folder) <= 200 and not String.starts_with?(folder, "/") and
             Enum.all?(String.split(folder, "/"), &(&1 not in [".", ".."])) and
             not String.contains?(folder, ["\\", <<0>>]),
           do: invalid!("Use a relative collection folder without traversal segments.")

    if Map.get(r.fields, "collection") in ~w(skills agents) do
      meta = Vault.metadata!(r)

      if Enum.any?(
           Repo.all(
             from other in Record,
               where: other.kind == "document" and other.id != ^(r.id || zero())
           ),
           fn other ->
             Map.get(other.fields, "collection") == r.fields["collection"] and
               Vault.metadata!(other).name == meta.name
           end
         ),
         do: conflict!("A definition with that name already exists in this collection.")

      for id <- meta.skill_ids do
        sk = reference!(id, ["document"])

        unless sk.fields["collection"] == "skills",
          do: invalid!("Profiles must reference shared skill IDs.")
      end
    end

    :ok
  end

  def validate!(%Record{kind: "member"} = r) do
    handle = r.fields["handle"]

    unless is_binary(handle) and Regex.match?(~r/\A[A-Za-z][A-Za-z0-9_.-]{0,63}\z/, handle),
      do:
        invalid!(
          "Member handle must start with a letter and contain letters, digits, underscores, dots or hyphens."
        )

    duplicate!(
      r,
      fn other -> String.downcase(other.fields["handle"]) == String.downcase(handle) end,
      "Member handle already exists."
    )
  end

  def validate!(%Record{kind: "tag"} = r) do
    color = Map.get(r.fields, "color", "#dce9de")

    unless is_binary(color) and Regex.match?(~r/\A#[0-9a-fA-F]{6}\z/, color),
      do: invalid!("Tag color must be a six-digit hex color.")

    duplicate!(
      r,
      fn other ->
        other.fields["project_id"] == r.fields["project_id"] and
          String.downcase(other.title) == String.downcase(r.title)
      end,
      "Tag name already exists in this project."
    )
  end

  def validate!(%Record{kind: "task"} = r) do
    if id = r.fields["owner_member_id"], do: reference!(id, ["member"])
    priority = Map.get(r.fields, "priority", "normal")
    unless priority in ~w(low normal high urgent), do: invalid!("Invalid task priority.")

    for id <- list!(Map.get(r.fields, "tag_ids", []), 100) do
      tag = reference!(id, ["tag"])

      unless tag.fields["project_id"] == r.fields["project_id"],
        do: invalid!("Task tags must belong to the task's project.")
    end

    case {r.fields["executor_type"], r.fields["executor_id"]} do
      {nil, nil} ->
        :ok

      {"member", id} ->
        reference!(id, ["member"])

      {"agent", id} ->
        uuid!(id)
        credential = Repo.get(Meidan.Accounts.Credential, id)

        unless credential && is_nil(credential.revoked_at),
          do: invalid!("Select an active agent connection.")

      _ ->
        invalid!("Select an executor type and its stable ID.")
    end

    links = list!(Map.get(r.fields, "links", []), 100)
    Enum.each(links, &validate_link!/1)
    unique_ids!(links)
    checklist = list!(Map.get(r.fields, "checklist", []), 100)

    for item <- checklist do
      keys!(item, ~w(id text done))
      uuid!(item["id"])
      text!(item["text"], 1000)
      unless is_boolean(item["done"]), do: invalid!("Checklist completion must be true or false.")
    end

    unique_ids!(checklist)
    :ok
  end

  def validate!(_), do: :ok
  def mentions!(ids), do: Enum.each(list!(ids, 20), &reference!(&1, ["member"]))

  def reference!(id, kinds) do
    uuid!(id)
    value = Repo.get(Record, id)

    unless value && value.kind in kinds,
      do: invalid!("Reference must identify an existing #{Enum.join(kinds, " or ")}.")

    value
  end

  def external_url?(url) when is_binary(url) do
    uri = URI.parse(url)

    byte_size(url) <= 4096 and String.valid?(url) and not Regex.match?(~r/[\x00-\x20]/, url) and
      uri.scheme in ["http", "https"] and is_binary(uri.host) and uri.host != "" and
      is_nil(uri.userinfo)
  rescue
    _ -> false
  end

  def external_url?(_), do: false

  defp validate_link!(link) do
    keys!(link, ~w(id target_id url label))
    uuid!(link["id"])
    if label = link["label"], do: text!(label, 300)

    case {link["target_id"], link["url"]} do
      {id, nil} when is_binary(id) ->
        reference!(id, ~w(document task project))

      {nil, url} when is_binary(url) ->
        unless external_url?(url),
          do: invalid!("Links must use HTTP(S), without embedded credentials.")

      _ ->
        invalid!("A task link needs either one internal record ID or one external URL.")
    end
  end

  defp duplicate!(r, predicate, message) do
    if Repo.all(
         from other in Record, where: other.kind == ^r.kind and other.id != ^(r.id || zero())
       )
       |> Enum.any?(predicate), do: conflict!(message)

    :ok
  end

  defp unique_ids!(items) do
    ids = Enum.map(items, & &1["id"])

    unless Enum.uniq(ids) == ids,
      do: invalid!("Link and checklist IDs must be unique within the task.")
  end

  defp list!(value, limit) do
    unless is_list(value) and length(value) <= limit,
      do: invalid!("Expected a list of at most #{limit} items.")

    value
  end

  defp text!(text, limit),
    do:
      unless(is_binary(text) and String.trim(text) != "" and byte_size(text) <= limit,
        do: invalid!("Text must contain 1 to #{limit} bytes.")
      )

  defp keys!(value, allowed),
    do:
      unless(is_map(value) and Enum.all?(Map.keys(value), &(&1 in allowed)),
        do: invalid!("Unknown item fields.")
      )

  defp uuid!(id),
    do:
      unless(match?({:ok, _}, Ecto.UUID.cast(id)),
        do: invalid!("Reference must contain a valid UUID.")
      )

  defp zero, do: "00000000-0000-0000-0000-000000000000"
  defp invalid!(message), do: raise(Workspace.Error, code: :invalid, message: message)
  defp conflict!(message), do: raise(Workspace.Error, code: :conflict, message: message)
end
