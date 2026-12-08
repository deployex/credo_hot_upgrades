defmodule CredoHotUpgrades.Check.ClosureInOptions do
  use Credo.Check,
    id: "CHU0005",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      An anonymous function, or a capture of a local function, is tied to the
      version of the module that built it. Once that module is replaced the
      value is dead, and calling it raises `BadFunctionError`.

      The same rule reaches past state, ETS and messages into anything a
      library keeps and calls back into later. A child specification is kept
      by its supervisor and used again at every restart:
      `{Task, fn -> warm_cache() end}` fails on the restart after the module
      that built the `fn` is replaced. A connection pool keeps `configure:`
      and `after_connect:` the same way, a `Telemetry.Metrics` reporter keeps
      `measurement:`, `tag_values:`, `keep:` and `drop:`, and `:ssl` keeps
      `sni_fun:` and `verify_fun:`.

      Pass `{MyApp.Cache, :warm, []}` or a capture of an exported function
      wherever a library asks for one of these, not an inline `fn`.
      """
    ]

  alias CredoHotUpgrades.AST

  @option_keys [
    :configure,
    :after_connect,
    :measurement,
    :tag_values,
    :keep,
    :drop,
    :sni_fun,
    :verify_fun
  ]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, aliases))
  end

  # {Task, fn -> ... end} / {Agent, fn -> ... end}, typically in a children list.
  # Elixir quotes a genuine 2-tuple as a literal pair, never as {:{}, _, [...]}.
  defp traverse(
         {{:__aliases__, _, [_]} = module_ast, closure_candidate} = ast,
         issues,
         issue_meta,
         aliases
       ) do
    case AST.module_name(module_ast, aliases) do
      module when module in ["Task", "Agent"] ->
        flag_if_closure(ast, closure_candidate, issues, issue_meta, "{#{module}, fn}")

      _ ->
        {ast, issues}
    end
  end

  # keyword-list entries: configure: fn ..., tag_values: &tags/1, ...
  defp traverse({key, value} = ast, issues, issue_meta, _aliases) when key in @option_keys do
    flag_if_closure(ast, value, issues, issue_meta, "#{key}:")
  end

  defp traverse(ast, issues, _issue_meta, _aliases), do: {ast, issues}

  defp flag_if_closure(ast, value, issues, issue_meta, trigger) do
    if AST.closure?(value) do
      {ast, [issue_for(issue_meta, ast, trigger) | issues]}
    else
      {ast, issues}
    end
  end

  defp issue_for(issue_meta, ast, trigger) do
    format_issue(issue_meta,
      message:
        "A local function kept in #{trigger}. It is called again later, by code that " <>
          "may no longer exist once this module is replaced. Pass a capture through the " <>
          "module, &__MODULE__.name/arity with the function public, or {module, function, args}.",
      trigger: trigger,
      line_no: AST.line(ast)
    )
  end
end
