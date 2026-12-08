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
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    sink_issues = Credo.Code.prewalk(source_file, &traverse_sinks(&1, &2, issue_meta, aliases))
    state_issues = Credo.Code.prewalk(source_file, &traverse_genserver_state(&1, &2, issue_meta))
    sink_issues ++ state_issues
  end

  # :ets.insert/:persistent_term.put/Process.put/GenServer.cast&call with a closure
  # anywhere in the argument that is kept past the call.
  defp traverse_sinks(ast, issues, issue_meta, aliases) do
    case sink_value(ast, aliases) do
      {label, value} ->
        if AST.holds_closure?(value) do
          {ast, [issue_for(issue_meta, ast, label) | issues]}
        else
          {ast, issues}
        end

      nil ->
        bare_send(ast, issues, issue_meta)
    end
  end

  defp sink_value(ast, aliases) do
    with {module, fun, arity} <- AST.remote_call_mfa(ast),
         name = AST.module_name(module, aliases),
         {:ok, index} <- Map.fetch(@sinks, {name, fun, arity}) do
      {_, _, args} = ast
      {"#{name}.#{fun}", Enum.at(args, index)}
    else
      _ -> nil
    end
  end

  defp bare_send({:send, meta, [_dest, message]} = ast, issues, issue_meta) do
    if AST.holds_closure?(message) do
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

  defp closures_in_returned_state(clause, issue_meta) do
    case AST.clause_blocks(clause) do
      nil ->
        []

      blocks ->
        {_, found} = Macro.prewalk(blocks, [], &collect_state_closures(&1, &2, issue_meta))
        found
    end
  end

  # Only the state in the tuple the clause actually returns, never a map or a
  # tuple built mid-body for local use: `resource = %{restart: fn p -> ... end}`
  # passed straight to another function never outlives the call that built it,
  # the same as a closure used on the spot anywhere else.
  defp collect_state_closures(node, acc, issue_meta) do
    case returned_state(node) do
      nil ->
        {node, acc}

      state ->
        acc =
          if sequence_holds_closure?(state),
            do: [issue_for(issue_meta, node, "state") | acc],
            else: acc

        {node, map_closures_in_state(state, issue_meta) ++ acc}
    end
  end

  # A map anywhere inside the state, however deep (nested in a tuple or a list
  # that is the state), never a map that lives outside the state subtree.
  defp map_closures_in_state(state, issue_meta) do
    {_, found} =
      Macro.prewalk(state, [], fn sub_node, acc ->
        case map_pairs(sub_node) do
          nil -> {sub_node, acc}
          pairs -> {sub_node, closure_issues(pairs, sub_node, issue_meta) ++ acc}
        end
      end)

    found
  end

  # The state in what a callback returns: {:ok, state}, {:noreply, state, timeout},
  # {:reply, reply, state}, {:stop, reason, state}, {:stop, reason, reply, state}.
  defp returned_state({tag, state}) when tag in [:ok, :noreply], do: state
  defp returned_state({:{}, _, [tag, state, _]}) when tag in [:ok, :noreply], do: state
  defp returned_state({:{}, _, [tag, _, state]}) when tag in [:reply, :stop], do: state
  defp returned_state({:{}, _, [:reply, _, state, _]}), do: state
  defp returned_state({:{}, _, [:stop, _, _, state]}), do: state
  defp returned_state(_), do: nil

  # A state that is a tuple or a list, with a closure in it or in a tuple or a list
  # inside it. A map or a struct is left to the pairs above, which name the key.
  defp sequence_holds_closure?({left, right}),
    do: element_closure?(left) or element_closure?(right)

  defp sequence_holds_closure?({:{}, _, elements}), do: Enum.any?(elements, &element_closure?/1)

  defp sequence_holds_closure?(elements) when is_list(elements),
    do: Enum.any?(elements, &element_closure?/1)

  defp sequence_holds_closure?(_), do: false

  defp element_closure?(element), do: AST.closure?(element) or sequence_holds_closure?(element)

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

  defp issue_for(issue_meta, ast, trigger) do
    format_issue(issue_meta,
      message:
        "A local function kept past this call, in #{trigger}. It fails with " <>
          "BadFunctionError once the module that built it is replaced. Keep data or " <>
          "{module, function, args}, or a capture through the module such as " <>
          "&__MODULE__.name/arity with the function public.",
      trigger: trigger,
      line_no: AST.line(ast)
    )
  end
end
