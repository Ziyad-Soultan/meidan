defmodule Meidan.Diff do
  @moduledoc "Paired line and inline differences for a review, with text kept separate from markup."
  def rows(before, after_body) do
    old = lines(before)
    new = lines(after_body)
    {rows, _, _} = build(List.myers_difference(old, new), 1, 1)
    rows
  end

  defp lines(""), do: []
  defp lines(body), do: String.split(String.trim_trailing(body, "\n"), "\n")
  defp build([], old, new), do: {[], old, new}

  defp build([{:del, left}, {:ins, right} | rest], old, new),
    do: changed(left, right, rest, old, new)

  defp build([{:ins, right}, {:del, left} | rest], old, new),
    do: changed(left, right, rest, old, new)

  defp build([{:del, left} | rest], old, new), do: changed(left, [], rest, old, new)
  defp build([{:ins, right} | rest], old, new), do: changed([], right, rest, old, new)

  defp build([{:eq, equal} | rest], old, new) do
    rows =
      equal
      |> Enum.with_index()
      |> Enum.map(fn {text, i} -> row("equal", text, text, old + i, new + i) end)

    {tail, next_old, next_new} = build(rest, old + length(equal), new + length(equal))
    {rows ++ tail, next_old, next_new}
  end

  defp changed(left, right, rest, old, new) do
    count = max(length(left), length(right))

    rows =
      if count == 0 do
        []
      else
        for i <- 0..(count - 1) do
          a = Enum.at(left, i)
          b = Enum.at(right, i)

          kind =
            cond do
              a == nil -> "insert"
              b == nil -> "delete"
              true -> "replace"
            end

          row(kind, a || "", b || "", if(a != nil, do: old + i), if(b != nil, do: new + i))
        end
      end

    {tail, next_old, next_new} = build(rest, old + length(left), new + length(right))
    {rows ++ tail, next_old, next_new}
  end

  defp row(kind, before, after_body, old, new) do
    differences = String.myers_difference(before, after_body)
    left = for {tag, text} <- differences, tag != :ins, do: %{text: text, changed: tag == :del}
    right = for {tag, text} <- differences, tag != :del, do: %{text: text, changed: tag == :ins}

    %{
      kind: kind,
      before: before,
      after: after_body,
      old_line: old,
      new_line: new,
      left: left,
      right: right
    }
  end
end
