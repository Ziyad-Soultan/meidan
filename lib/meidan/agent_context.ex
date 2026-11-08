defmodule Meidan.AgentContext do
  @moduledoc "One read-only interface shared by MCP and HTTP context clients."
  alias Meidan.{Vault, Workspace, Worktrees}

  def tools do
    [
      {"context_bootstrap",
       "Read the published skill and agent-profile catalog for a new session. Record the revisions; load full definitions on demand. This does not grant permissions or execute agents.",
       %{profile_id: :string}},
      {"vault_catalog",
       "List published skills and agent profiles with stable IDs and revisions. Supports explicit pagination.",
       %{collection: :string, offset: :integer, limit: :integer}},
      {"vault_search",
       "Search current published vault pages by text and collection. Does not search private agent transcripts or drafts.",
       %{q: :string, collection: :string, offset: :integer, limit: :integer}},
      {"vault_read",
       "Read an exact published page, skill or agent-profile revision. Use the catalog's version to retain session consistency. Large pages use explicit character pagination.",
       %{id: {:required, :string}, version: :integer, offset: :integer, limit: :integer}},
      {"record_read",
       "Read a canonical task, project, member or page by stable ID and optional published revision. Instruction definitions require an explicit revision. No credentials, drafts or private transcripts are returned.",
       %{id: {:required, :string}, version: :integer, offset: :integer, limit: :integer}}
    ]
  end

  def call(name, arguments) when is_map(arguments) do
    args = Map.new(arguments, fn {k, v} -> {to_string(k), v} end)
    dispatch(name, args)
  end

  defp dispatch("context_bootstrap", args), do: Vault.manifest(args["profile_id"])

  defp dispatch("vault_catalog", args) do
    catalog = Vault.catalog()

    entries =
      case Map.get(args, "collection", "all") do
        "skills" -> catalog.skills
        "agents" -> catalog.agents
        "all" -> catalog.skills ++ catalog.agents
        _ -> invalid!("Catalog collection must be skills, agents, or all.")
      end

    paginate(entries, args, :definitions, 50)
  end

  defp dispatch("vault_search", args) do
    collection = Map.get(args, "collection", "all")
    unless collection in ~w(all pages skills agents), do: invalid!("Unknown vault collection.")

    results =
      Vault.pages(%{"q" => Map.get(args, "q", ""), "collection" => collection})
      |> Enum.map(fn r ->
        %{
          id: r.id,
          title: r.title,
          collection: Vault.collection(r),
          version: r.version,
          digest: Worktrees.sha(r.body),
          snippet: String.slice(Vault.content(r.body), 0, 220),
          href: Vault.href(r)
        }
      end)

    paginate(results, args, :pages, 50)
  end

  defp dispatch("vault_read", args) do
    version = if Map.has_key?(args, "version"), do: integer!(args["version"], 1, 2_000_000_000)
    require_instruction_revision!(args["id"], version)
    page = Vault.definition!(args["id"], version)
    offset = integer!(Map.get(args, "offset", 0), 0, 100_000)
    limit = integer!(Map.get(args, "limit", 12_000), 1, 20_000)
    total = String.length(page.body)
    text = String.slice(page.body, offset, limit)
    next = offset + String.length(text)

    page
    |> Map.put(:body, text)
    |> Map.merge(%{
      offset: offset,
      total_characters: total,
      has_more: next < total,
      next_offset: if(next < total, do: next)
    })
  end

  defp dispatch("record_read", args) do
    version = if Map.has_key?(args, "version"), do: integer!(args["version"], 1, 2_000_000_000)
    record = require_instruction_revision!(args["id"], version)

    snapshot =
      if version,
        do: Workspace.revision!(record.id, version),
        else: Workspace.record_snapshot(record)

    offset = integer!(Map.get(args, "offset", 0), 0, 100_000)
    limit = integer!(Map.get(args, "limit", 12_000), 1, 20_000)
    body = String.slice(snapshot["body"], offset, limit)
    next = offset + String.length(body)
    total = String.length(snapshot["body"])

    Map.merge(snapshot, %{
      "body" => body,
      "offset" => offset,
      "total_characters" => total,
      "has_more" => next < total,
      "next_offset" => if(next < total, do: next)
    })
  end

  defp dispatch(_, _), do: invalid!("Unknown read-only context operation.")

  defp require_instruction_revision!(id, version) do
    record = Workspace.record!(id)

    if record.kind == "document" and Vault.collection(record) in ~w(skills agents) and
         is_nil(version),
       do:
         invalid!(
           "Read instruction definitions with the explicit published revision from the catalog."
         )

    record
  end

  defp paginate(entries, args, key, max_limit) do
    offset = integer!(Map.get(args, "offset", 0), 0, 1_000_000)
    limit = integer!(Map.get(args, "limit", 20), 1, max_limit)
    page = Enum.slice(entries, offset, limit)
    next = offset + length(page)

    %{
      key => page,
      :total => length(entries),
      :has_more => next < length(entries),
      :next_offset => if(next < length(entries), do: next)
    }
  end

  defp integer!(value, min, max) when is_integer(value) and value >= min and value <= max,
    do: value

  defp integer!(value, min, max) when is_binary(value) do
    case Integer.parse(value) do
      {n, ""} when n >= min and n <= max -> n
      _ -> invalid!("Invalid numeric context parameter.")
    end
  end

  defp integer!(_, _, _), do: invalid!("Invalid numeric context parameter.")
  defp invalid!(message), do: raise(Workspace.Error, code: :invalid, message: message)
end
