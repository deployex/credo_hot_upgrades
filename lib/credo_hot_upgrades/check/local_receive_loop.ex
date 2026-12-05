defmodule CredoHotUpgrades.Check.LocalReceiveLoop do
  use Credo.Check,
    id: "CHU0007",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      The VM keeps two versions of a module, the current one and the old one,
      and a process executing old code stays there until it makes a fully
      qualified call. A process that loops by calling its own function without
      the module name stays on the version it started on forever:

          defp loop(state) do
            receive do
              msg -> loop(handle(msg, state))   # never leaves the old code
            end
          end

      The old code does not stay for long, it is purged when the release is
      made permanent, and any process still running it is killed, blocking the
      next deploy. Call `__MODULE__.loop(...)` instead. A `GenServer` is fine,
      its loop belongs to the library.
      """
    ]

  alias CredoHotUpgrades.AST

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse({kind, _, [signature, _blocks]} = ast, issues, issue_meta)
       when kind in [:def, :defp] do
    case {fun_name(signature), AST.clause_blocks(ast)} do
      {name, body} when is_nil(name) or is_nil(body) ->
        {ast, issues}

      {name, body} ->
        if body |> receive_clause_bodies() |> Enum.any?(&bare_local_call?(&1, name)) do
          {ast, [issue_for(issue_meta, ast, name) | issues]}
        else
          {ast, issues}
        end
    end
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}

  defp fun_name({:when, _, [{name, _, _} | _]}) when is_atom(name), do: name
  defp fun_name({name, _, args}) when is_atom(name) and is_list(args), do: name
  defp fun_name(_), do: nil

  defp receive_clause_bodies(body) do
    {_, bodies} =
      Macro.prewalk(body, [], fn
        {:receive, _, [opts]} = node, acc when is_list(opts) ->
          # the clauses of the receive and the one of its `after`, a loop on a
          # timer recurses from there
          clause_bodies =
            for block <- [:do, :after],
                {:->, _, [_pattern, clause_body]} <- opts |> Keyword.get(block, []) |> List.wrap() do
              clause_body
            end

          {node, acc ++ clause_bodies}

        node, acc ->
          {node, acc}
      end)

    bodies
  end

  defp bare_local_call?(clause_body, name) do
    {_, found?} =
      Macro.prewalk(clause_body, false, fn
        {^name, _, args} = node, _acc when is_list(args) -> {node, true}
        node, acc -> {node, acc}
      end)

    found?
  end

  defp issue_for(issue_meta, ast, name) do
    format_issue(issue_meta,
      message:
        "#{name}/_ calls itself by its bare name inside a receive loop. It never leaves " <>
          "the code version it started on, call __MODULE__.#{name}(...) instead.",
      trigger: to_string(name),
      line_no: AST.line(ast)
    )
  end
end
