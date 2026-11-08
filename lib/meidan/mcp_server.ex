defmodule Meidan.MCPServer do
  @moduledoc "Read-only, authenticated MCP access to published workspace context."
  use Hermes.Server, name: "Meidan", version: "0.2.0", capabilities: [:tools]
  alias Hermes.Server.{Frame, Response}
  @impl true
  def init(_client, frame) do
    frame =
      Enum.reduce(Meidan.AgentContext.tools(), frame, fn {name, description, schema}, frame ->
        Frame.register_tool(frame, name,
          input_schema: schema,
          description: description,
          annotations: %{readOnlyHint: true, destructiveHint: false, openWorldHint: false}
        )
      end)

    {:ok, frame}
  end

  @impl true
  def handle_tool_call(name, args, frame) do
    result = Meidan.AgentContext.call(name, args)
    {:reply, Response.tool() |> Response.json(result), frame}
  rescue
    e in Meidan.Workspace.Error ->
      {:reply, Response.tool() |> Response.error("#{e.code}: #{e.message}"), frame}
  end
end
