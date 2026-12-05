defmodule CredoHotUpgrades.Check.SupervisorInitSideEffects do
  use Credo.Check,
    id: "CHU0012",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      The appup instruction a hot upgrade uses to update a supervisor,
      `{update, Module, supervisor}`, loads the new supervisor module and
      re-reads `init/1` to get its new child specifications. Re-reading means
      running it, on the live supervisor process, the same call that ran when
      the node booted: `supervisor:code_change/3` in OTP calls
      `Module:init(Args)` directly.

      A side effect sitting in a supervisor's `init/1`, an `ets:new/2` with a
      name already taken, a second `:telemetry.attach`, an
      `Application.put_env/3`, runs again and fails or duplicates work on that
      second call, even though nothing about the supervisor's own behaviour
      needed it to. Keep a supervisor's `init/1` free of side effects, the
      same discipline `Application.start/2` already asks for: a hot upgrade
      can call this one a second time on a node that never restarted.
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
    {"Application", :put_env}
  ]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse({:defmodule, _, _} = ast, issues, issue_meta) do
    if AST.uses_behaviour?(ast, :Supervisor) do
      new_issues =
        ast
        |> AST.def_clauses(:init)
        |> Enum.flat_map(&side_effects_in_clause(&1, issue_meta))

      {ast, new_issues ++ issues}
    else
      {ast, issues}
    end
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}

  defp side_effects_in_clause(clause, issue_meta) do
    case AST.clause_blocks(clause) do
      nil ->
        []

      blocks ->
        {_, found} = Macro.prewalk(blocks, [], &collect_side_effect(&1, &2, issue_meta))
        found
    end
  end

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
        "#{AST.module_name(module)}.#{fun} called in a supervisor's init/1. A hot " <>
          "upgrade of this supervisor runs init/1 again, on the live process. Do it in " <>
          "a child of the supervisor, which is started once.",
      trigger: "#{AST.module_name(module)}.#{fun}",
      line_no: AST.line(node)
    )
  end
end
