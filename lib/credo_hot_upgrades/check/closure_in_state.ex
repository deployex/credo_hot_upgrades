defmodule CredoHotUpgrades.Check.ClosureInState do
  use Credo.Check,
    id: "CHU0002",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      An `fn`, or a capture of a *local* function, points at the version of
      the module that built it. Once that module is replaced by a hot
      upgrade, the value is dead and calling it raises `BadFunctionError`,
      in a process that was fine for however long it has been running.

          def init(_), do: {:ok, %{on_done: fn r -> notify(r) end}}        # flagged
          def handle_cast({:watch, f}, s), do: {:noreply, %{s | cb: &helper/1}}  # flagged
          def a, do: :ets.insert(:jobs, {id, fn -> run() end})            # flagged

      Flagged wherever the value is kept for later: the state a `GenServer`
      callback returns, an `:ets.insert`, a `:persistent_term.put`, a
      `Process.put`, or a message sent with `send/2`, `GenServer.cast/2` or
      `GenServer.call/2,3`. A closure used on the spot
      (`Enum.map(xs, fn ... end)`) is not, it never outlives the call that
      created it.

          {:ok, %{on_done: &MyApp.Notifier.notify/1}}      # external capture, always current
          {:ok, %{on_done: {MyApp.Notifier, :notify}}}     # or {module, function} to apply
      """
    ]

  alias CredoHotUpgrades.AST

  # {module, function, arity} => index of the argument that is kept past the call.
  @sinks %{
    {":ets", :insert, 2} => 1,
    {"ets", :insert, 2} => 1,
    {":persistent_term", :put, 2} => 1,
    {"persistent_term", :put, 2} => 1,
    {"Process", :put, 2} => 1,
    {"Process", :send, 3} => 1,
    {"Kernel", :send, 2} => 1,
    {"GenServer", :cast, 2} => 1,
    {"GenServer", :call, 2} => 1,
    {"GenServer", :call, 3} => 1
  }

  @genserver_callbacks [:init, :handle_call, :handle_cast, :handle_info, :handle_continue]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    sink_issues = Credo.Code.prewalk(source_file, &traverse_sinks(&1, &2, issue_meta))
    state_issues = Credo.Code.prewalk(source_file, &traverse_genserver_state(&1, &2, issue_meta))
    sink_issues ++ state_issues
  end

  # :ets.insert/:persistent_term.put/Process.put/GenServer.cast&call with a closure
  # anywhere in the argument that is kept past the call.
  defp traverse_sinks(ast, issues, issue_meta) do
    case sink_value(ast) do
      {label, value} ->
        if contains_closure?(value) do
          {ast, [issue_for(issue_meta, ast, label) | issues]}
        else
          {ast, issues}
        end

      nil ->
        bare_send(ast, issues, issue_meta)
    end
  end

  defp sink_value(ast) do
    with {module, fun, arity} <- AST.remote_call_mfa(ast),
         name = AST.module_name(module),
         {:ok, index} <- Map.fetch(@sinks, {name, fun, arity}) do
      {_, _, args} = ast
      {"#{name}.#{fun}", Enum.at(args, index)}
    else
      _ -> nil
    end
  end

  defp bare_send({:send, meta, [_dest, message]} = ast, issues, issue_meta) do
    if contains_closure?(message) do
      {ast, [issue_for(issue_meta, {:send, meta, nil}, "send") | issues]}
    else
      {ast, issues}
    end
  end

  defp bare_send(ast, issues, _issue_meta), do: {ast, issues}

  # GenServer.cast/2 and GenServer.call/2,3 with a closure anywhere in the message argument.
  defp traverse_genserver_state({:defmodule, _, _} = ast, issues, issue_meta) do
    if AST.uses_behaviour?(ast, :GenServer) do
      new_issues =
        @genserver_callbacks
        |> Enum.flat_map(&AST.def_clauses(ast, &1))
        |> Enum.flat_map(&closures_in_returned_state(&1, issue_meta))

      {ast, new_issues ++ issues}
    else
      {ast, issues}
    end
  end

  defp traverse_genserver_state(ast, issues, _issue_meta), do: {ast, issues}

  defp closures_in_returned_state({_, _, [_signature, [do: body]]}, issue_meta) do
    {_, found} = Macro.prewalk(body, [], &collect_state_closures(&1, &2, issue_meta))
    found
  end

  defp closures_in_returned_state(_, _issue_meta), do: []

  defp collect_state_closures(node, acc, issue_meta) do
    case map_pairs(node) do
      nil -> {node, acc}
      pairs -> {node, closure_issues(pairs, node, issue_meta) ++ acc}
    end
  end

  defp closure_issues(pairs, node, issue_meta) do
    for {key, value} <- pairs, AST.closure?(value) do
      issue_for(issue_meta, node, "#{key}:")
    end
  end

  # %{base | k: v, ...} update
  defp map_pairs({:%{}, _, [{:|, _, [_base, updates]}]}) when is_list(updates) do
    if Keyword.keyword?(updates), do: updates, else: nil
  end

  # %{k: v, ...} literal
  defp map_pairs({:%{}, _, pairs}) when is_list(pairs) do
    if Keyword.keyword?(pairs), do: pairs, else: nil
  end

  defp map_pairs(_), do: nil

  defp contains_closure?(ast) do
    {_, found?} =
      Macro.prewalk(ast, false, fn node, acc ->
        if acc do
          {node, true}
        else
          {node, AST.closure?(node)}
        end
      end)

    found?
  end

  defp issue_for(issue_meta, ast, trigger) do
    format_issue(issue_meta,
      message:
        "A local function kept past this call, in #{trigger}. It fails with " <>
          "BadFunctionError once the module that built it is replaced.",
      trigger: trigger,
      line_no: AST.line(ast)
    )
  end
end
