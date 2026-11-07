defmodule Meidan.Worktrees do
  @moduledoc "App-owned Markdown worktrees. This module does not execute agents or merge code."
  defmodule Error do
    defexception [:message]
  end

  @limit 100_000

  def create(root, id, before, after_body) do
    path = path!(root, id)
    validate_text!(before)
    validate_text!(after_body)

    :global.trans({{__MODULE__, Path.expand(root)}, self()}, fn ->
      if File.exists?(path), do: raise(Error, "Attempt already has a worktree")
      repository = Path.join(root, "repository")
      File.mkdir_p!(repository)

      if not File.exists?(Path.join(repository, ".git")),
        do: git!(repository, ["init", "-b", "main"])

      File.write!(Path.join(repository, "document.md"), before)
      git!(repository, ["add", "--", "document.md"])
      git!(repository, ["commit", "--allow-empty", "-m", "Snapshot input for #{id}"])
      base = git!(repository, ["rev-parse", "HEAD"]) |> String.trim()
      git!(repository, ["worktree", "add", "-b", "draft/#{id}", path, base])
      write(root, id, after_body)
      %{"path" => path, "branch" => "draft/#{id}", "base_commit" => base}
    end)
  end

  def read(root, id) do
    artifact = artifact!(root, id)

    body =
      case File.open!(artifact, [:read, :binary], &IO.binread(&1, @limit + 1)) do
        :eof -> ""
        value -> value
      end

    validate_text!(body)
    body
  end

  def write(root, id, body) do
    validate_text!(body)
    File.write!(artifact!(root, id), body)
  end

  def review(root, id) do
    body = read(root, id)
    path = path!(root, id)
    unified = git!(path, ["diff", "--no-ext-diff", "--no-textconv", "HEAD", "--", "document.md"])
    changed = git!(path, ["diff", "--name-only", "HEAD"]) |> String.split("\n", trim: true)

    untracked =
      git!(path, ["ls-files", "--others", "--exclude-standard", "-z"])
      |> String.split(<<0>>, trim: true)

    extra =
      (changed ++ untracked) |> Enum.reject(&(&1 == "document.md")) |> Enum.uniq() |> Enum.sort()

    %{"unified" => unified, "digest" => sha(body), "extra_files" => extra, "path" => path}
  end

  def check(root, id) do
    read(root, id)
    {output, code} = git(path!(root, id), ["diff", "--check", "HEAD"])
    %{"passed" => code == 0, "output" => String.trim(output)}
  end

  def sha(body), do: :crypto.hash(:sha256, body) |> Base.encode16(case: :lower)

  defp path!(root, id) do
    unless is_binary(id) and Regex.match?(~r/\A[A-Za-z0-9_-]{1,80}\z/, id),
      do: raise(Error, "Invalid attempt identifier")

    parent = Path.expand(Path.join(root, "drafts"))
    File.mkdir_p!(parent)
    path = Path.join(parent, id)

    case File.lstat(path) do
      {:ok, %{type: :symlink}} -> raise Error, "Draft directory is a symbolic link"
      _ -> :ok
    end

    path
  end

  defp artifact!(root, id) do
    artifact = Path.join(path!(root, id), "document.md")

    case File.lstat(artifact) do
      {:ok, %{type: :regular, size: size}} when size <= @limit -> artifact
      _ -> raise Error, "Artifact is missing, oversized, or not a regular file"
    end
  end

  defp validate_text!(body) do
    unless is_binary(body) and byte_size(body) <= @limit and String.valid?(body),
      do: raise(Error, "Artifact must be UTF-8 text of at most 100 KB")
  end

  defp git!(cwd, args) do
    case git(cwd, args) do
      {output, 0} -> output
      {output, _} -> raise Error, "Git operation failed: #{String.slice(output, 0, 1000)}"
    end
  end

  defp git(cwd, args) do
    executable = System.find_executable("git") || raise(Error, "Git is required")

    System.cmd(
      executable,
      [
        "-c",
        "core.hooksPath=/dev/null",
        "-c",
        "commit.gpgsign=false",
        "-c",
        "user.name=Meidan",
        "-c",
        "user.email=meidan@localhost" | args
      ],
      cd: cwd,
      stderr_to_stdout: true,
      env: [
        {"GIT_CONFIG_GLOBAL", "/dev/null"},
        {"GIT_CONFIG_NOSYSTEM", "1"},
        {"GIT_DIR", nil},
        {"GIT_WORK_TREE", nil},
        {"GIT_INDEX_FILE", nil},
        {"LC_ALL", "C"}
      ]
    )
  end
end
