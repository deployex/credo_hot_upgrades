defmodule CredoHotUpgrades.Check.CompileTimeEnv do
  use Credo.Check,
    id: "CHU0001",
    base_priority: :normal,
    category: :warning,
    explanations: [
      check: """
      A module attribute is evaluated once, when the module is compiled.
      `@url Application.get_env(:myapp, :url)` or
      `@url System.get_env("APP_URL")` bakes in whatever that machine's
      environment held at build time, not the environment of the node that
      eventually runs the release.

      A hot upgrade loads the compiled module as-is: it never re-evaluates
      the attribute, so the value stays wrong until a full deploy rebuilds
      the module. Read the configuration at runtime instead, or use
      `Application.compile_env/3`, which at least fails the boot of a release
      where the compiled and the running value disagree rather than silently
      keeping the stale one.
      """
    ]

  alias CredoHotUpgrades.AST

  @flagged [
    {"Application", :get_env},
    {"Application", :fetch_env!},
    {"Application", :fetch_env},
    {"System", :get_env}
  ]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, aliases))
  end

  defp traverse({:@, _, [{attr_name, _, [value]}]} = ast, issues, issue_meta, aliases)
       when is_atom(attr_name) and attr_name not in [:moduledoc, :doc, :typedoc] do
    case flagged_call(value, aliases) do
      nil -> {ast, issues}
      {module, fun} -> {ast, [issue_for(issue_meta, ast, attr_name, module, fun) | issues]}
    end
  end

  defp traverse(ast, issues, _issue_meta, _aliases), do: {ast, issues}

  defp flagged_call(value, aliases) do
    {_, found} =
      Macro.prewalk(value, nil, fn node, acc ->
        {node, acc || match_flagged(node, aliases)}
      end)

    found
  end

  defp match_flagged(node, aliases) do
    case AST.remote_call_mfa(node) do
      {module, fun, _arity} ->
        name = AST.module_name(module, aliases)
        if {name, fun} in @flagged, do: {name, fun}

      nil ->
        nil
    end
  end

  defp issue_for(issue_meta, ast, attr_name, module, fun) do
    format_issue(issue_meta,
      message:
        "@#{attr_name} reads #{module}.#{fun} at compile time. A hot upgrade loads this " <>
          "module as-is and never re-evaluates the attribute. Read the value in a " <>
          "function, where it is used.",
      trigger: "@#{attr_name}",
      line_no: AST.line(ast)
    )
  end
end
