defmodule Meidan.Vault.Markdown do
  @moduledoc "Parse Markdown once for safe rendering and explicit link discovery. No remote content is fetched."
  alias Meidan.RecordFields

  @tags ~w(p h1 h2 h3 h4 h5 h6 ul ol li blockquote pre code strong em del hr br table thead tbody tr th td)
  def ast(body) do
    case EarmarkParser.as_ast(body) do
      {_, tree, _} -> tree
    end
  end

  def destinations(body), do: collect(ast(body)) |> Enum.uniq()

  def internal_id(url) when is_binary(url) do
    case Regex.run(
           ~r/\A(?:meidan:\/\/pages\/|\/vault\/)([a-fA-F0-9-]{36})(?:#[A-Za-z0-9_-]+)?\z/,
           url,
           capture: :all_but_first
         ) do
      [id] -> if match?({:ok, _}, Ecto.UUID.cast(id)), do: id
      _ -> nil
    end
  end

  def internal_id(_), do: nil
  def html(body), do: body |> ast() |> render()
  defp collect(nodes) when is_list(nodes), do: Enum.flat_map(nodes, &collect/1)

  defp collect({"a", attrs, children, _}),
    do: [attr(attrs, "href") | collect(children)] |> Enum.reject(&is_nil/1)

  defp collect({tag, _, _, _}) when tag in ["code", "pre", "script", "style"], do: []
  defp collect({_, _, children, _}), do: collect(children)
  defp collect(_), do: []
  defp render(nodes) when is_list(nodes), do: Enum.map_join(nodes, &render/1)
  defp render(text) when is_binary(text), do: escape(text)

  defp render({"a", attrs, children, _}) do
    href = attr(attrs, "href")
    target = internal_id(href)

    cond do
      target ->
        "<a href=\"/vault/#{escape(target)}\">#{render(children)}</a>"

      RecordFields.external_url?(href) ->
        "<a href=\"#{escape(href)}\" rel=\"noopener noreferrer\" target=\"_blank\">#{render(children)}</a>"

      is_binary(href) and Regex.match?(~r/\A#[A-Za-z0-9_-]+\z/, href) ->
        "<a href=\"#{escape(href)}\">#{render(children)}</a>"

      true ->
        render(children)
    end
  end

  defp render({"img", attrs, _, _}),
    do:
      "<span class=\"image-placeholder\">[Image: #{escape(attr(attrs, "alt") || "image")}]</span>"

  defp render({tag, attrs, children, meta}) do
    if tag in @tags and not (Map.get(meta, :verbatim, false) and tag not in ["pre", "code"]) do
      extras =
        if tag in ["h1", "h2", "h3", "h4", "h5", "h6"],
          do: " id=\"#{escape(anchor(children))}\"",
          else: ""

      if tag in ["br", "hr"],
        do: "<#{tag}>",
        else: "<#{tag}#{extras}>#{render(children)}</#{tag}>"
    else
      opening = "<" <> tag <> Enum.map_join(attrs, fn {k, v} -> " #{k}=\"#{v}\"" end) <> ">"
      escape(opening) <> render(children) <> escape("</#{tag}>")
    end
  end

  defp render(_), do: ""

  defp attr(attrs, key) do
    case List.keyfind(attrs, key, 0) do
      {_, value} -> value
      _ -> nil
    end
  end

  defp anchor(children),
    do:
      children
      |> Enum.filter(&is_binary/1)
      |> Enum.join(" ")
      |> String.downcase()
      |> String.replace(~r/[^\p{L}\p{N}]+/u, "-")
      |> String.trim("-")

  defp escape(value), do: value |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
