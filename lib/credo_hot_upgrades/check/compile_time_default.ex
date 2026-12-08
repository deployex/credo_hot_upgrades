defmodule CredoHotUpgrades.Check.CompileTimeDefault do
  use Credo.Check,
    id: "CHU0015",
    base_priority: :normal,
    category: :warning,
    explanations: [
      check: """
      `defstruct`, Ecto's `field/2,3` and Ash's `attribute/2,3` all take
      `default:` as an expression, not a function to call later. A call
      written there runs once, when this module compiles, and the result is
      baked into the module as a literal:

          defstruct created_at: DateTime.utc_now()               # one timestamp, forever
          field :id, :binary_id, default: Ecto.UUID.generate()   # one id, every row
          attribute :created_at, :utc_datetime, default: DateTime.utc_now()

      This is already wrong on an ordinary compile: every struct, or every
      row that relies on the schema default, gets the one value computed
      when the module was built. A hot upgrade adds nothing new to that
      mistake, it only removes the one event, a full deploy, that would
      otherwise have quietly refreshed it the next time this module changed.
      The frozen value stays whatever it was at this release's build, for
      as long as nothing rebuilds the module.

      For `defstruct`, compute the value in a constructor function instead
      of a struct default. For Ecto's `field`, use `autogenerate: {Module,
      function, args}`, which runs once per insert, not `default:`. For
      Ash's `attribute`, pass a captured zero-arity function,
      `&DateTime.utc_now/0`, or `{Module, function, args}`, either of which
      Ash calls when the value is needed, not the result of calling it here.

      This check looks at `defstruct`, and at `default:` inside a `schema`,
      `embedded_schema`, or Ash `attributes` block. A literal, a variable, or
      a module attribute there is left alone: a module attribute was
      already computed once, where `CompileTimeEnv` looks, and the others
      are not computed at all.
      """
    ]

  alias CredoHotUpgrades.AST

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse({:defstruct, _, [fields]} = ast, issues, issue_meta) when is_list(fields) do
    {ast, defstruct_issues(fields, issue_meta) ++ issues}
  end

  defp traverse({block, _, args} = ast, issues, issue_meta)
       when block in [:schema, :embedded_schema] and is_list(args) do
    {ast, default_issues(args, :field, "Ecto field", issue_meta) ++ issues}
  end

  defp traverse({:attributes, _, args} = ast, issues, issue_meta) when is_list(args) do
    {ast, default_issues(args, :attribute, "Ash attribute", issue_meta) ++ issues}
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}

  defp defstruct_issues(fields, issue_meta) do
    for {key, value} <- fields, AST.call?(value) do
      issue_for(issue_meta, value, "defstruct #{key}:")
    end
  end

  # The do-block of a `schema`/`embedded_schema`/`attributes` call, scanned for
  # every `field`/`attribute` call in it, matched by name alone: the same risk
  # LiveViewClosure already takes with `assign`/`attach_hook`/`stream`.
  defp default_issues(args, call_name, label, issue_meta) do
    case List.last(args) do
      [do: body] ->
        {_, found} =
          Macro.prewalk(body, [], &collect_default(&1, &2, call_name, label, issue_meta))

        Enum.reverse(found)

      _ ->
        []
    end
  end

  defp collect_default({name, _, call_args} = node, acc, call_name, label, issue_meta)
       when name == call_name and is_list(call_args) do
    case call_args |> List.last() |> default_value() do
      nil ->
        {node, acc}

      value ->
        if AST.call?(value) do
          {node, [issue_for(issue_meta, value, "#{label} default:") | acc]}
        else
          {node, acc}
        end
    end
  end

  defp collect_default(node, acc, _call_name, _label, _issue_meta), do: {node, acc}

  defp default_value(opts) when is_list(opts) do
    if Keyword.keyword?(opts), do: opts[:default]
  end

  defp default_value(_opts), do: nil

  defp issue_for(issue_meta, ast, trigger) do
    format_issue(issue_meta,
      message:
        "A call kept as #{trigger} runs once, when this module compiles, not once per " <>
          "struct or row. A hot upgrade loads this module as compiled and never reruns " <>
          "it, so the frozen value stays whatever it was at this release's build. " <>
          "Compute it where the value is used, not as this expression.",
      trigger: trigger,
      line_no: AST.line(ast)
    )
  end
end
