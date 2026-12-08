defmodule CredoHotUpgrades.Check.LocalAcceptLoop do
  use Credo.Check,
    id: "CHU0008",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      The same problem as a local receive loop, for a process that waits in
      `:gen_tcp.accept/1,2`, `:ssl.transport_accept/1,2` or `:socket.accept/1,2`
      instead of `receive`:

          defp accept_loop(listen) do
            {:ok, socket} = :gen_tcp.accept(listen)
            serve(socket)
            accept_loop(listen)   # never leaves the old code
          end

      This process is not a `gen_server`, so it cannot be suspended, and a bare
      recursive call stays on the code version it started on, blocking the
      next deploy's purge. Call `__MODULE__.accept_loop(listen)`, or let
      ThousandIsland or Ranch own the loop instead.
      """
    ]

  alias CredoHotUpgrades.AST

  @accept_calls [
    {":gen_tcp", :accept},
    {"gen_tcp", :accept},
    {":ssl", :transport_accept},
    {"ssl", :transport_accept},
    {":socket", :accept},
    {"socket", :accept}
  ]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, aliases))
  end

  defp traverse({kind, _, [signature, _blocks]} = ast, issues, issue_meta, aliases)
       when kind in [:def, :defp] do
    case {fun_name(signature), AST.clause_blocks(ast)} do
      {name, body} when is_nil(name) or is_nil(body) ->
        {ast, issues}

      {name, body} ->
        if accept_call?(body, aliases) and bare_local_call?(body, name) do
          {ast, [issue_for(issue_meta, ast, name) | issues]}
        else
          {ast, issues}
        end
    end
  end

  defp traverse(ast, issues, _issue_meta, _aliases), do: {ast, issues}

  defp fun_name({:when, _, [{name, _, _} | _]}) when is_atom(name), do: name
  defp fun_name({name, _, args}) when is_atom(name) and is_list(args), do: name
  defp fun_name(_), do: nil

  defp accept_call?(body, aliases) do
    {_, found?} =
      Macro.prewalk(body, false, fn node, acc ->
        case AST.remote_call_mfa(node) do
          {module, fun, _arity} ->
            {node, acc or {AST.module_name(module, aliases), fun} in @accept_calls}

          nil ->
            {node, acc}
        end
      end)

    found?
  end

  defp bare_local_call?(body, name) do
    {_, found?} =
      Macro.prewalk(body, false, fn
        {^name, _, args} = node, _acc when is_list(args) -> {node, true}
        node, acc -> {node, acc}
      end)

    found?
  end

  defp issue_for(issue_meta, ast, name) do
    format_issue(issue_meta,
      message:
        "#{name}/_ calls itself by its bare name after an accept/recv call. It never " <>
          "leaves the code version it started on, call __MODULE__.#{name}(...) instead.",
      trigger: to_string(name),
      line_no: AST.line(ast)
    )
  end
end
