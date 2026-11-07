defmodule Meidan.WorktreesTest do
  use ExUnit.Case, async: false
  alias Meidan.Worktrees

  setup do
    root = Path.join(System.tmp_dir!(), "meidan-worktree-#{Ecto.UUID.generate()}")
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  test "each task attempt gets a real branch and separate working directory", %{root: root} do
    info = Worktrees.create(root, "attempt-a", "Original\n", "Proposed\n")
    assert File.dir?(info["path"])
    assert Worktrees.read(root, "attempt-a") == "Proposed\n"
    assert File.read!(Path.join(root, "repository/document.md")) == "Original\n"
    {branches, 0} = System.cmd("git", ["-C", Path.join(root, "repository"), "branch"])
    assert branches =~ "draft/attempt-a"
    assert String.length(info["base_commit"]) == 40
    assert Worktrees.review(root, "attempt-a")["unified"] =~ "+Proposed"
  end

  test "competing attempts retain their own inputs and edits", %{root: root} do
    Worktrees.create(root, "attempt-a", "Base A\n", "Draft A\n")
    Worktrees.create(root, "attempt-b", "Base B\n", "Draft B\n")
    assert Worktrees.read(root, "attempt-a") == "Draft A\n"
    assert Worktrees.read(root, "attempt-b") == "Draft B\n"
    assert Worktrees.review(root, "attempt-a")["unified"] =~ "-Base A"
    assert Worktrees.review(root, "attempt-b")["unified"] =~ "-Base B"
  end

  test "external file edits are visible without claiming they are approved", %{root: root} do
    info = Worktrees.create(root, "attempt-a", "Before\n", "Initial draft\n")
    File.write!(Path.join(info["path"], "document.md"), "Edited by an external tool\n")
    assert Worktrees.read(root, "attempt-a") == "Edited by an external tool\n"
    assert Worktrees.review(root, "attempt-a")["unified"] =~ "+Edited by an external tool"
  end

  test "unsafe attempt names never escape managed storage", %{root: root} do
    for name <- ["../escape", "/absolute", "a/b", "", "a;touch-pwned"] do
      assert_raise Meidan.Worktrees.Error, fn ->
        Worktrees.create(root, name, "Before", "After")
      end
    end
  end

  test "symbolic links are rejected for both read and write", %{root: root} do
    info = Worktrees.create(root, "attempt-a", "Before", "After")
    outside = Path.join(root, "private.txt")
    File.write!(outside, "private")
    artifact = Path.join(info["path"], "document.md")
    File.rm!(artifact)
    File.ln_s!(outside, artifact)
    assert_raise Meidan.Worktrees.Error, fn -> Worktrees.read(root, "attempt-a") end
    assert_raise Meidan.Worktrees.Error, fn -> Worktrees.write(root, "attempt-a", "overwrite") end
    assert File.read!(outside) == "private"
  end

  test "untracked files and whitespace failures are reported", %{root: root} do
    info = Worktrees.create(root, "attempt-a", "Before\n", "After   \n")
    File.write!(Path.join(info["path"], "unexpected.txt"), "not part of this proposal")
    assert Worktrees.review(root, "attempt-a")["extra_files"] == ["unexpected.txt"]
    check = Worktrees.check(root, "attempt-a")
    refute check["passed"]
    assert check["output"] =~ "trailing whitespace"
  end

  test "a duplicate attempt cannot overwrite existing work", %{root: root} do
    Worktrees.create(root, "attempt-a", "Before", "Keep this")

    assert_raise Meidan.Worktrees.Error, fn ->
      Worktrees.create(root, "attempt-a", "New", "Lost")
    end

    assert Worktrees.read(root, "attempt-a") == "Keep this"
  end

  test "an empty document is a readable deletion proposal", %{root: root} do
    Worktrees.create(root, "delete-content", "Remove this content\n", "")
    assert Worktrees.read(root, "delete-content") == ""
    assert Worktrees.review(root, "delete-content")["unified"] =~ "-Remove this content"
    assert Worktrees.check(root, "delete-content")["passed"]
  end

  test "oversized and non-text artifacts are rejected", %{root: root} do
    info = Worktrees.create(root, "attempt-a", "Before", "After")

    assert_raise Meidan.Worktrees.Error, fn ->
      Worktrees.write(root, "attempt-a", String.duplicate("a", 100_001))
    end

    File.write!(Path.join(info["path"], "document.md"), <<255, 254>>)
    assert_raise Meidan.Worktrees.Error, fn -> Worktrees.read(root, "attempt-a") end
  end
end
