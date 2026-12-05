defmodule CredoHotUpgrades.AST do
  @moduledoc """
  Small, shared AST predicates used by more than one check.

  None of this does data-flow analysis. Every function answers a narrow
  syntactic question about one node, the same way the rest of Credo's own
  checks do.
  """

  @doc """
  True for an anonymous function (`fn ... end`) or a capture of a *local*
  function (`&foo/1`, `&(&1 + 1)`).

  False for a capture of a remote function, whatever names the module:
  an alias (`&Module.foo/1`), `__MODULE__` (`&__MODULE__.foo/1`), an atom
  (`&:erlang.send/2`) or a variable (`&module.foo/1`). All of them resolve
  through the module by name when called, and survive a hot upgrade of the
  module that merely captured them.
  """
  def closure?({:fn, _, _}), do: true

  def closure?({:&, _, [{:/, _, [{{:., _, [_module, fun]}, _, []}, arity]}]})
      when is_atom(fun) and is_integer(arity) do
    false
  end

  def closure?({:&, _, [{:/, _, [{_fun, _, _}, _arity]}]}), do: true
  def closure?({:&, _, [_]}), do: true
  def closure?(_), do: false

  @doc "True for a remote call `Mod.fun(...)` or `:mod.fun(...)`, false otherwise."
  def remote_call?({{:., _, [_module, _fun]}, _, _args}), do: true
  def remote_call?(_), do: false

  @doc """
  The `{module_ast, function_name, arity}` of a remote call, or `nil`.

  `module_ast` is the raw alias/atom AST, use `module_name/1` to turn it
  into a list of atoms or a plain atom.
  """
  def remote_call_mfa({{:., _, [module, fun]}, _, args}) when is_atom(fun) do
    {module, fun, length(args)}
  end

  def remote_call_mfa(_), do: nil

  @doc "Turns a module reference AST (`{:__aliases__, _, [:Foo, :Bar]}` or an atom) into a dotted name."
  def module_name({:__aliases__, _, parts}), do: Enum.join(parts, ".")
  def module_name(atom) when is_atom(atom), do: Atom.to_string(atom)
  def module_name(_), do: nil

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
