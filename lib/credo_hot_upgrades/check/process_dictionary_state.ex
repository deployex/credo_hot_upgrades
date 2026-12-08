defmodule CredoHotUpgrades.Check.ProcessDictionaryState do
  use Credo.Check,
    id: "CHU0009",
    base_priority: :normal,
    category: :warning,
    explanations: [
      check: """
      `code_change/3` sees and returns the state a `GenServer` callback holds,
      and nothing else. A value kept with `Process.put/2` is not part of that
      state, is never passed to `code_change/3`, and is not migrated by a hot
      upgrade: it stays exactly as an earlier callback left it, under the new
      code, until something in the new code overwrites it or the process
      restarts.

      Keep anything a later release might need to reshape in the state a
      callback returns, not the process dictionary.
      """
    ]

  alias CredoHotUpgrades.AST

  @genserver_callbacks [:init, :handle_call, :handle_cast, :handle_info, :handle_continue]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, aliases))
  end

  defp traverse({:defmodule, _, _} = ast, issues, issue_meta, aliases) do
    if AST.uses_behaviour?(ast, :GenServer) do
      new_issues =
        @genserver_callbacks
        |> Enum.flat_map(&AST.def_clauses(ast, &1))
        |> Enum.flat_map(&process_put_in_clause(&1, issue_meta, aliases))

      {ast, new_issues ++ issues}
    else
      {ast, issues}
    end
  end

  defp traverse(ast, issues, _issue_meta, _aliases), do: {ast, issues}

  defp process_put_in_clause(clause, issue_meta, aliases) do
    case AST.clause_blocks(clause) do
      nil ->
        []

      blocks ->
        {_, found} = Macro.prewalk(blocks, [], &collect_process_put(&1, &2, issue_meta, aliases))
        found
    end
  end

  defp collect_process_put(node, acc, issue_meta, aliases) do
    if process_put_call?(node, aliases) do
      {node, [issue_for(issue_meta, node) | acc]}
    else
      {node, acc}
    end
  end

  defp process_put_call?(node, aliases) do
    case AST.remote_call_mfa(node) do
      {module, :put, 2} -> AST.module_name(module, aliases) == "Process"
      _ -> false
    end
  end

  defp issue_for(issue_meta, node) do
    format_issue(issue_meta,
      message:
        "Process.put/2 in a GenServer callback. code_change/3 migrates the state a " <>
          "callback returns, never the process dictionary. Keep the value in the state " <>
          "the callback returns.",
      trigger: "Process.put",
      line_no: AST.line(node)
    )
  end
end
