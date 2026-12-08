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

      The same holds for setup done through a library or a function of the
      project, `MyApp.Instrumentation.setup()` or `attach_handlers()`, which
      this check cannot open. It reports every call in `start/2` whose result
      is not used: a call made for what it does, not for what it returns.
      `Logger` and `IO` are left alone. Name other modules to leave alone with
      the `allowed` parameter, `allowed: ["MyApp.Banner"]`.
      """,
      params: [allowed: "Modules whose calls in `start/2` are not reported."]
    ],
    param_defaults: [allowed: []]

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

  @always_allowed ["Logger", "IO"]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    allowed = @always_allowed ++ Params.get(params, :allowed, __MODULE__)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, allowed, aliases))
  end

  defp traverse({:defmodule, _, _} = ast, issues, issue_meta, allowed, aliases) do
    if AST.uses_behaviour?(ast, :Application) do
      clauses = AST.def_clauses(ast, :start)

      new_issues =
        Enum.flat_map(clauses, &side_effects_in_clause(&1, issue_meta, aliases)) ++
          Enum.flat_map(clauses, &unused_calls_in_clause(&1, issue_meta, allowed, aliases))

      {ast, new_issues ++ issues}
    else
      {ast, issues}
    end
  end

  defp traverse(ast, issues, _issue_meta, _allowed, _aliases), do: {ast, issues}

  # Every statement of start/2 but the last, when it is a call whose result is
  # not used: written alone, or matched against a pattern that binds nothing.
  defp unused_calls_in_clause(clause, issue_meta, allowed, aliases) do
    case AST.clause_blocks(clause) do
      [{:do, {:__block__, _, statements}} | _] ->
        statements
        |> Enum.drop(-1)
        |> Enum.map(&unused_call(&1, aliases))
        |> Enum.reject(&(is_nil(&1) or listed?(&1) or allowed?(&1, allowed)))
        |> Enum.map(&unused_call_issue(issue_meta, &1))

      _ ->
        []
    end
  end

  defp unused_call({:=, _, [pattern, call]}, aliases) do
    if binds_nothing?(pattern), do: unused_call(call, aliases)
  end

  defp unused_call({{:., _, [module, fun]}, _, args} = call, aliases)
       when is_atom(fun) and is_list(args) do
    case AST.module_name(module, aliases) do
      nil -> nil
      name -> {call, name, fun}
    end
  end

  defp unused_call({fun, meta, args} = call, _aliases) when is_atom(fun) and is_list(args) do
    if local_call?(fun, meta), do: {call, nil, fun}
  end

  defp unused_call(_, _aliases), do: nil

  # A call to a function of the module, not a special form, an operator or a macro
  # such as `if` or `case`, which are written without parentheses.
  defp local_call?(fun, meta) do
    Keyword.has_key?(meta, :closing) and not Macro.operator?(fun, 1) and
      not Macro.operator?(fun, 2) and fun not in [:__block__, :%{}, :{}, :<<>>, :fn]
  end

  defp binds_nothing?(pattern) do
    {_, binds?} =
      Macro.prewalk(pattern, false, fn
        {name, _, context} = node, acc when is_atom(name) and is_atom(context) ->
          {node, acc or not String.starts_with?(Atom.to_string(name), "_")}

        node, acc ->
          {node, acc}
      end)

    not binds?
  end

  defp listed?({_call, module, fun}), do: {module, fun} in @side_effects

  defp allowed?({_call, module, _fun}, allowed), do: module in allowed

  defp unused_call_issue(issue_meta, {call, module, fun}) do
    name = if module, do: "#{module}.#{fun}", else: "#{fun}"

    format_issue(issue_meta,
      message:
        "#{name} is called in Application.start/2 and its result is not used, so it is " <>
          "there for what it sets up. A hot upgrade does not run start/2 again. Do the " <>
          "setup in a supervised process, or expose a function an upgrade can call again.",
      trigger: name,
      line_no: AST.line(call)
    )
  end

  defp side_effects_in_clause(clause, issue_meta, aliases) do
    case AST.clause_blocks(clause) do
      nil ->
        []

      blocks ->
        {_, found} = Macro.prewalk(blocks, [], &collect_side_effect(&1, &2, issue_meta, aliases))
        found
    end
  end

  defp collect_side_effect(node, acc, issue_meta, aliases) do
    case matched_side_effect(node, aliases) do
      nil -> {node, acc}
      {module, fun} -> {node, [issue_for(issue_meta, node, module, fun) | acc]}
    end
  end

  defp matched_side_effect(node, aliases) do
    case AST.remote_call_mfa(node) do
      {module, fun, _arity} ->
        name = AST.module_name(module, aliases)
        if {name, fun} in @side_effects, do: {name, fun}

      nil ->
        nil
    end
  end

  defp issue_for(issue_meta, node, module, fun) do
    format_issue(issue_meta,
      message:
        "#{module}.#{fun} called in Application.start/2. A hot upgrade " <>
          "does not run start/2 again, so this never refreshes without a full deploy. Do " <>
          "it in a supervised process, or expose a function an upgrade can call again.",
      trigger: "#{module}.#{fun}",
      line_no: AST.line(node)
    )
  end
end
