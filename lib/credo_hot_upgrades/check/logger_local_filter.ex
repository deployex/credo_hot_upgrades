defmodule CredoHotUpgrades.Check.LoggerLocalFilter do
  use Credo.Check,
    id: "CHU0004",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      `:logger` filters have the same lifetime as a Telemetry handler, and the
      same failure. `:logger.add_primary_filter/2` and `add_handler_filter/3`
      keep whatever fun they were given for as long as the node runs it.

      A closure over the module that attached it fails once that module is
      replaced by a hot upgrade. `:logger` catches the error, removes the
      filter, and logs `removed_failing_filter`: whatever that filter was
      dropping or redacting goes through unfiltered from then on, with one line
      to say the filter is gone and none to say what it was protecting.

      Pass `{&MyApp.LogFilters.drop_health/2, []}`, not an `fn` or a local
      capture.
      """
    ]

  alias CredoHotUpgrades.AST

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, aliases))
  end

  defp traverse(ast, issues, issue_meta, aliases) do
    case AST.remote_call_mfa(ast) do
      {module, :add_primary_filter, 2} ->
        check_filter_arg(module, ast, 1, issues, issue_meta, aliases, "add_primary_filter")

      {module, :add_handler_filter, 3} ->
        check_filter_arg(module, ast, 2, issues, issue_meta, aliases, "add_handler_filter")

      _ ->
        {ast, issues}
    end
  end

  defp check_filter_arg(module, {_, _, args} = ast, index, issues, issue_meta, aliases, fun_name) do
    if logger?(module, aliases) and filter_tuple_has_closure?(Enum.at(args, index)) do
      {ast, [issue_for(issue_meta, ast, fun_name) | issues]}
    else
      {ast, issues}
    end
  end

  defp logger?(module, aliases), do: AST.module_name(module, aliases) in [":logger", "logger"]

  defp filter_tuple_has_closure?({:{}, _, [fun_ast, _extra]}), do: AST.closure?(fun_ast)
  defp filter_tuple_has_closure?({fun_ast, _extra}), do: AST.closure?(fun_ast)
  defp filter_tuple_has_closure?(_), do: false

  defp issue_for(issue_meta, ast, fun_name) do
    format_issue(issue_meta,
      message:
        ":logger.#{fun_name}/_ given a local function here. :logger removes a filter " <>
          "that fails after the module it closes over is replaced, silently. Pass " <>
          "{&__MODULE__.name/2, arg} with the function public.",
      trigger: "logger.#{fun_name}",
      line_no: AST.line(ast)
    )
  end
end
