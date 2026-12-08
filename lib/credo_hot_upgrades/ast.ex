defmodule CredoHotUpgrades.AST do
  @moduledoc """
  Small, shared AST predicates used by more than one check.

  None of this does data-flow analysis. Every function answers a narrow
  syntactic question about one node, the same way the rest of Credo's own
  checks do.
  """

  @kernel_functions Kernel.__info__(:functions)

  @doc """
  True for an anonymous function (`fn ... end`) or a capture of a *local*
  function (`&foo/1`, `&(&1 + 1)`).

  False for a capture of a remote function, whatever names the module:
  an alias (`&Module.foo/1`), `__MODULE__` (`&__MODULE__.foo/1`), an atom
  (`&:erlang.send/2`) or a variable (`&module.foo/1`). All of them resolve
  through the module by name when called, and survive a hot upgrade of the
  module that merely captured them. So does a capture of a function of
  `Kernel`, `&length/1`, which is `&:erlang.length/1` once compiled.
  """
  def closure?({:fn, _, _}), do: true

  def closure?({:&, _, [{:/, _, [{{:., _, [_module, fun]}, _, []}, arity]}]})
      when is_atom(fun) and is_integer(arity) do
    false
  end

  # `&length/1` is `&:erlang.length/1`: a function of Kernel is imported, and a capture
  # of an imported function is a remote one. Its macros, `&is_nil/1` or `&to_string/1`,
  # are not in this list, and a capture of a macro is an anonymous function.
  def closure?({:&, _, [{:/, _, [{fun, _, context}, arity]}]})
      when is_atom(fun) and is_atom(context) and is_integer(arity) do
    {fun, arity} not in @kernel_functions
  end

  def closure?({:&, _, [{:/, _, [{_fun, _, _}, _arity]}]}), do: true
  def closure?({:&, _, [_]}), do: true
  def closure?(_), do: false

  @doc """
  True when the value holds a closure that is kept with it: the value is one,
  or it is a tuple, a list, a map or a struct with one somewhere inside.

  The arguments of a call are not looked at. In
  `{:rows, Enum.map(rows, &format/1)}` the capture is used by `Enum.map/2`
  while the tuple is built, and what is kept is the list it returns.
  """
  def holds_closure?(ast) do
    cond do
      closure?(ast) -> true
      is_list(ast) -> Enum.any?(ast, &holds_closure?/1)
      true -> holds_closure_in_data?(ast)
    end
  end

  # {a, b}, written as it is, and a keyword or map pair
  defp holds_closure_in_data?({left, right}), do: holds_closure?(left) or holds_closure?(right)
  # {a, b, c}
  defp holds_closure_in_data?({:{}, _, elements}), do: holds_closure?(elements)
  # %{k: v} and %{map | k: v}
  defp holds_closure_in_data?({:%{}, _, pairs}), do: holds_closure?(pairs)
  defp holds_closure_in_data?({:|, _, [_base, updates]}), do: holds_closure?(updates)
  # %Struct{k: v}
  defp holds_closure_in_data?({:%, _, [_name, map]}), do: holds_closure?(map)
  defp holds_closure_in_data?(_), do: false

  @doc "True for a remote call `Mod.fun(...)` or `:mod.fun(...)`, false otherwise."
  def remote_call?({{:., _, [_module, _fun]}, _, _args}), do: true
  def remote_call?(_), do: false

  @doc """
  True for a function call written where a value is expected: `Mod.fun(...)`,
  `:mod.fun(...)`, or a bare `fun(...)` written with parentheses, so it runs
  right there rather than holding a value already computed.

  False for a literal, a variable, a module attribute, an anonymous function,
  a capture, and a macro or operator written without the parentheses of a
  call: `if`, `case`, `+`, a sigil. Each of those is either not a call at
  all, or no narrower than this check needs: a capture and an anonymous
  function do not run until something calls them, data stays data, and a
  macro without a call's own parentheses is not what a config value flags
  this check for.
  """
  def call?(ast), do: remote_call?(ast) or bare_local_call?(ast)

  defp bare_local_call?({name, meta, args}) when is_atom(name) and is_list(args) do
    Keyword.has_key?(meta, :closing) and not Macro.operator?(name, length(args)) and
      name not in [:__block__, :%{}, :{}, :<<>>, :fn]
  end

  defp bare_local_call?(_), do: false

  @doc """
  The `{module_ast, function_name, arity}` of a remote call, or `nil`.

  `module_ast` is the raw alias/atom AST, use `module_name/1` to turn it
  into a list of atoms or a plain atom.
  """
  def remote_call_mfa({{:., _, [module, fun]}, _, args}) when is_atom(fun) do
    {module, fun, length(args)}
  end

  def remote_call_mfa(_), do: nil

  @doc """
  Turns a module reference AST (`{:__aliases__, _, [:Foo, :Bar]}` or an atom)
  into a dotted name, or `nil` when it does not statically name one.

  `__MODULE__.Foo` is a valid alias at compile time, but its AST is an
  `:__aliases__` whose first part is the `__MODULE__` node itself rather
  than an atom. Which module that resolves to is only known once the
  module compiles, so it can never match one of the known modules a check
  looks for, and the only correct answer here is `nil`, not a crash.
  """
  def module_name({:__aliases__, _, parts}) do
    if Enum.all?(parts, &is_atom/1), do: Enum.join(parts, "."), else: nil
  end

  def module_name(atom) when is_atom(atom), do: Atom.to_string(atom)
  def module_name(_), do: nil

  @doc """
  `module_name/1`, resolved through the alias table `aliases/1` builds.

  `P.put/2` in a file with `alias Process, as: P` resolves to `"Process"`,
  the same name a check already looks for. Only a single-part reference
  (`P`, never `P.Sub`) is looked up, a check here only ever matches a
  module by its own, undotted name, and `aliases/1` only ever maps one.
  """
  def module_name({:__aliases__, _, [part]} = ast, aliases) when is_atom(part) do
    Map.get(aliases, Atom.to_string(part), module_name(ast))
  end

  def module_name(ast, _aliases), do: module_name(ast)

  @doc """
  Every name an `alias` directive in this file makes local, mapped to the
  module it names: `alias Process, as: P` maps `"P"` to `"Process"`, and
  `alias MyApp.Nested` maps `"Nested"` to `"MyApp.Nested"`, the same name
  Elixir itself would resolve either one to.

  Flat across the whole file, not scoped to where each alias is written:
  two aliases of the same local name in different scopes are rare enough
  that a check seeing the wrong one is an acceptable trade, the same one
  every check here already makes by working from syntax, not a compile.
  """
  def aliases(ast) do
    {_, found} = Macro.prewalk(ast, %{}, &collect_alias/2)
    found
  end

  defp collect_alias(
         {:alias, _, [{{:., _, [{:__aliases__, _, base}, :{}]}, _, parts}]} = node,
         acc
       ) do
    acc =
      Enum.reduce(parts, acc, fn
        {:__aliases__, _, part}, acc when is_list(part) ->
          local = part |> List.last() |> Atom.to_string()
          Map.put(acc, local, module_name({:__aliases__, [], base ++ part}))

        _, acc ->
          acc
      end)

    {node, acc}
  end

  defp collect_alias({:alias, _, [module_ast, opts]} = node, acc) when is_list(opts) do
    {node, put_alias(acc, module_ast, opts[:as])}
  end

  defp collect_alias({:alias, _, [module_ast]} = node, acc) do
    {node, put_alias(acc, module_ast, nil)}
  end

  defp collect_alias(node, acc), do: {node, acc}

  defp put_alias(acc, module_ast, as_ast) do
    case module_name(module_ast) do
      full when is_binary(full) ->
        local = if as_ast, do: module_name(as_ast), else: last_segment(full)
        if is_binary(local), do: Map.put(acc, local, full), else: acc

      nil ->
        acc
    end
  end

  defp last_segment(full), do: full |> String.split(".") |> List.last()

  @doc """
  Finds a `def`/`defp` clause by name anywhere at the top level of a module's
  `do` block, returning its clauses (there can be more than one, for
  different arities or pattern matches).
  """
  def def_clauses({:defmodule, _, [_name, [do: {:__block__, _, body}]]}, fun_name) do
    collect_def_clauses(body, fun_name)
  end

  def def_clauses({:defmodule, _, [_name, [do: body]]}, fun_name) do
    collect_def_clauses([body], fun_name)
  end

  def def_clauses(_, _fun_name), do: []

  defp collect_def_clauses(body, fun_name) do
    Enum.filter(body, fn
      {kind, _, [{^fun_name, _, _} | _]} when kind in [:def, :defp] -> true
      {kind, _, [{:when, _, [{^fun_name, _, _} | _]} | _]} when kind in [:def, :defp] -> true
      _ -> false
    end)
  end

  @doc """
  The blocks of a `def`/`defp` clause, as the keyword list Elixir quotes them
  into: `[do: body]`, and `rescue:`, `catch:`, `else:` and `after:` when the
  function has them. `nil` for a clause with no body.

  Walk the whole list to look at everything the function does, or take `:do`
  from it for its statements.
  """
  def clause_blocks({kind, _, [_signature, blocks]})
      when kind in [:def, :defp] and is_list(blocks) do
    if Keyword.keyword?(blocks) and Keyword.has_key?(blocks, :do), do: blocks
  end

  def clause_blocks(_), do: nil

  @doc "True when the module body uses or implements the given behaviour (`GenServer`, `Supervisor`, `Application`, ...)."
  def uses_behaviour?({:defmodule, _, [_name, [do: {:__block__, _, body}]]}, behaviour) do
    Enum.any?(body, &behaviour_clause?(&1, behaviour))
  end

  def uses_behaviour?({:defmodule, _, [_name, [do: body]]}, behaviour) do
    behaviour_clause?(body, behaviour)
  end

  def uses_behaviour?(_, _), do: false

  defp behaviour_clause?({:use, _, [{:__aliases__, _, [behaviour]} | _]}, behaviour), do: true

  defp behaviour_clause?({:@, _, [{:behaviour, _, [{:__aliases__, _, [behaviour]}]}]}, behaviour),
    do: true

  defp behaviour_clause?(_, _), do: false

  @doc "The line number of an AST node, or `nil`."
  def line({_, meta, _}) when is_list(meta), do: meta[:line]
  def line(_), do: nil
end
