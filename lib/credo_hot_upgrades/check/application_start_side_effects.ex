defmodule CredoHotUpgrades.Check.ApplicationStartSideEffects do
  use Credo.Check,
    id: "CHU0010",
    base_priority: :normal,
    category: :warning,
    explanations: [
      check: """
      `Application.start/2` runs once, when the application boots. A hot
      upgrade does not run it again, so a patch or a hot-upgraded release
      cannot change what it set up there: an ETS table, a `:persistent_term`
      value, a telemetry handler, a logger filter.

      A release that adds a metric, a handler or a table entry is installed,
      and nothing exports or registers it until the node restarts. Do that
      setup in a supervised process instead, which starts fresh on every
      release that adds or changes it, or expose a function the new code can
      call explicitly to refresh it.
      """
    ]

  alias CredoHotUpgrades.AST

  @side_effects [
    {":ets", :new},
    {"ets", :new},
    {":persistent_term", :put},
    {"persistent_term", :put},
    {":telemetry", :attach},
    {"telemetry", :attach},
    {":telemetry", :attach_many},
    {"telemetry", :attach_many},
    {":logger", :add_primary_filter},
    {"logger", :add_primary_filter},
    {":logger", :add_handler},
    {"logger", :add_handler}
  ]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse({:defmodule, _, _} = ast, issues, issue_meta) do
    if AST.uses_behaviour?(ast, :Application) do
      new_issues =
        ast
        |> AST.def_clauses(:start)
        |> Enum.flat_map(&side_effects_in_clause(&1, issue_meta))

      {ast, new_issues ++ issues}
    else
      {ast, issues}
    end
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}

  defp side_effects_in_clause({_, _, [_signature, [do: body]]}, issue_meta) do
    {_, found} = Macro.prewalk(body, [], &collect_side_effect(&1, &2, issue_meta))
    found
  end

  defp side_effects_in_clause(_, _issue_meta), do: []

  defp collect_side_effect(node, acc, issue_meta) do
    case matched_side_effect(node) do
      nil -> {node, acc}
      {module, fun} -> {node, [issue_for(issue_meta, node, module, fun) | acc]}
    end
  end

  defp matched_side_effect(node) do
    case AST.remote_call_mfa(node) do
      {module, fun, _arity} ->
        if {AST.module_name(module), fun} in @side_effects, do: {module, fun}

      nil ->
        nil
    end
  end

  defp issue_for(issue_meta, node, module, fun) do
    format_issue(issue_meta,
      message:
        "#{AST.module_name(module)}.#{fun} called in Application.start/2. A hot upgrade " <>
          "does not run start/2 again, so this never refreshes without a full deploy.",
      trigger: "#{AST.module_name(module)}.#{fun}",
      line_no: AST.line(node)
    )
  end
end
