defmodule CredoHotUpgrades.Check.NoNif do
  use Credo.Check,
    id: "CHU0011",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      A module that calls `:erlang.load_nif/2` brings native code into the VM
      outside the normal code path. Replacing it in a running node has rules of
      its own: a new version of the module loads the shared object again, and
      that load fails with `on_load_failure` unless the library implements the
      `upgrade` callback, which few do. Inside a release upgrade that failure
      comes after the point of no return, the node restarts on the old release
      with everything its processes held gone.

      This check flags every module that loads a NIF, as a reminder to compare
      the module and the shared object between the two releases before deciding
      whether this one can be hot-upgraded at all. See "Do not hot-upgrade
      native code that changed" in
      [beam-hotupgrades](https://github.com/deployex/beam-hotupgrades).
      """
    ]

  alias CredoHotUpgrades.AST

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, aliases))
  end

  # `use Rustler` and `use Zig` define the function that loads the library
  defp traverse({:use, _, [{:__aliases__, _, [library]} | _]} = ast, issues, issue_meta, _aliases)
       when library in [:Rustler, :Zig] do
    {ast, [issue_for(issue_meta, ast, "use #{library}") | issues]}
  end

  defp traverse(ast, issues, issue_meta, aliases) do
    case AST.remote_call_mfa(ast) do
      {module, :load_nif, 2} ->
        if AST.module_name(module, aliases) in [":erlang", "erlang"] do
          {ast, [issue_for(issue_meta, ast, "load_nif") | issues]}
        else
          {ast, issues}
        end

      _ ->
        {ast, issues}
    end
  end

  defp issue_for(issue_meta, ast, trigger) do
    format_issue(issue_meta,
      message:
        "Loading a NIF here. A hot upgrade that changes this module or its shared " <>
          "object fails and restarts the node, unless the library defines the upgrade " <>
          "callback. Deploy such a release in full. See " <>
          "https://github.com/deployex/beam-hotupgrades#good-practices-for-a-project-that-can-be-hot-upgraded",
      trigger: trigger,
      line_no: AST.line(ast)
    )
  end
end
