defmodule CredoHotUpgrades.Check.CacheWithoutCodeChange do
  use Credo.Check,
    id: "CHU0014",
    base_priority: :normal,
    category: :warning,
    explanations: [
      check: """
      A `GenServer` that fills a `:persistent_term` or an ETS table keeps a
      cache outside of its own state. A hot upgrade replaces the code and
      leaves that cache as the old code wrote it:

          def handle_info(:refresh, state) do
            :persistent_term.put(@key, %{users: load_users()})
            {:noreply, state}
          end

      A release that adds `roles:` to that map, and reads it, is installed
      while the map still has no such key. Every reader raises until the cache
      is next refreshed, minutes later for a cache on a timer, never for one
      filled once in `init/1`.

      Define `code_change/3` and rebuild the cache there. The release handler
      calls it for this process while the upgrade is being installed:

          def code_change(_old_vsn, state, _extra) do
            :persistent_term.put(@key, build())
            {:ok, state}
          end

      That shortens the time the new code meets the old shape from the refresh
      interval to a fraction of a second, it does not remove it: the modules
      that read the cache can be loaded a few instructions before this
      callback runs. A reader that must never fail reads the new key with a
      default, `Map.get(cache, :roles, [])`, for the one release that adds it.

      `code_change/3` is only called in a release where this module changed.
      Keep what decides the shape of the cache in this module, so that a
      release that changes the shape changes the module too.

      This check reports a module that uses `GenServer`, writes with
      `:persistent_term.put/2` or `:ets.insert/2`, and defines no
      `code_change/3`. It does not look at what the cache holds, a cache whose
      shape never changes is reported too.
      """
    ]

  alias CredoHotUpgrades.AST

  @writes [{"persistent_term", :put, 2}, {"ets", :insert, 2}]

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    aliases = source_file |> Credo.SourceFile.ast() |> AST.aliases()
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta, aliases))
  end

  defp traverse({:defmodule, _, [_name, [do: body]]} = ast, issues, issue_meta, aliases) do
    with true <- AST.uses_behaviour?(ast, :GenServer),
         [] <- AST.def_clauses(ast, :code_change),
         [write | _] <- cache_writes(body, aliases) do
      {ast, [issue_for(issue_meta, write, aliases) | issues]}
    else
      _ -> {ast, issues}
    end
  end

  defp traverse(ast, issues, _issue_meta, _aliases), do: {ast, issues}

  # The writes of this module, in source order, leaving out the ones of a module nested in it.
  defp cache_writes(body, aliases) do
    {_, found} =
      Macro.prewalk(body, [], fn
        {:defmodule, _, _}, acc -> {nil, acc}
        node, acc -> if write?(node, aliases), do: {node, [node | acc]}, else: {node, acc}
      end)

    Enum.reverse(found)
  end

  defp write?(node, aliases) do
    case AST.remote_call_mfa(node) do
      {module, fun, arity} -> {AST.module_name(module, aliases), fun, arity} in @writes
      nil -> false
    end
  end

  defp issue_for(issue_meta, {{:., _, [module, fun]}, _, _} = write, aliases) do
    name = ":#{AST.module_name(module, aliases)}.#{fun}"

    format_issue(issue_meta,
      message:
        "This GenServer fills a cache with #{name} and defines no code_change/3. After a " <>
          "hot upgrade the cache still has the shape the old code wrote. Define " <>
          "code_change/3 in this module and rebuild the cache in it.",
      trigger: name,
      line_no: AST.line(write)
    )
  end
end
