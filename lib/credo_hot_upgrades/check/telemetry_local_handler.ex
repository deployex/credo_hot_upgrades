defmodule CredoHotUpgrades.Check.TelemetryLocalHandler do
  use Credo.Check,
    id: "CHU0003",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      `:telemetry.attach/4` and `:telemetry.attach_many/4` are called once, when
      the application boots, and keep the handler function for as long as the
      node lives. `:telemetry.attach(id, event, &handle_event/4, nil)` keeps a
      capture of the module version that attached it.

      After a hot upgrade of that module, the first event raises inside the
      handler, and Telemetry detaches a handler that fails: from then on the
      event is simply not handled, with one line in the log to say so.

      Attach `&MyApp.Telemetry.handle_event/4`, an export of the current module
      resolved by name, not a local capture or an anonymous function.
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
      {module, fun, 4} when fun in [:attach, :attach_many] ->
        if telemetry?(module, aliases) and closure_argument?(ast) do
          {ast, [issue_for(issue_meta, ast, fun) | issues]}
        else
          {ast, issues}
        end

      _ ->
        {ast, issues}
    end
  end

  defp telemetry?(module, aliases),
    do: AST.module_name(module, aliases) in [":telemetry", "telemetry"]

  defp closure_argument?({_, _, args}) when length(args) == 4 do
    args |> Enum.at(2) |> AST.closure?()
  end

  defp closure_argument?(_), do: false

  defp issue_for(issue_meta, ast, fun) do
    format_issue(issue_meta,
      message:
        ":telemetry.#{fun}/4 given a local function here. It keeps a capture of this " <>
          "module's current version and fails after the module is replaced. Attach " <>
          "&__MODULE__.name/4 with the function public.",
      trigger: "telemetry.#{fun}",
      line_no: AST.line(ast)
    )
  end
end
