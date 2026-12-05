defmodule CredoHotUpgrades.Check.OnLoad do
  use Credo.Check,
    id: "CHU0006",
    base_priority: :normal,
    category: :warning,
    explanations: [
      check: """
      `@on_load` runs once a module's code is loaded and before the module is
      available for use. A hot upgrade loads the new version of every module it
      touches, so a module already running gets its `on_load` function run a
      second time, on the same node, for code that was never cold-started.

      Code written assuming `on_load` only ever happens once (seeding a table,
      starting a watcher, registering something that cannot be registered
      twice) duplicates the work or raises on that second call. Guard it, or do
      that work from `Application.start/2` or a supervised process instead,
      neither of which a hot upgrade calls again on its own.
      """
    ]

  alias CredoHotUpgrades.AST

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse({:@, _, [{:on_load, _, _}]} = ast, issues, issue_meta) do
    {ast, [issue_for(issue_meta, ast) | issues]}
  end

  defp traverse({:-, _, [{:on_load, _, _}]} = ast, issues, issue_meta) do
    {ast, [issue_for(issue_meta, ast) | issues]}
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}

  defp issue_for(issue_meta, ast) do
    format_issue(issue_meta,
      message:
        "@on_load here will run again on every hot upgrade that loads this module, " <>
          "not only when the node boots. Make the function safe to run more than once, " <>
          "or do the work in a supervised process.",
      trigger: "on_load",
      line_no: AST.line(ast)
    )
  end
end
