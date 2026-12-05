defmodule CredoHotUpgrades.Check.LiveViewClosure do
  use Credo.Check,
    id: "CHU0013",
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      A LiveView or a LiveComponent is a process that lives as long as the page
      is open, often for hours, and its socket is its state. A function kept in
      that socket outlives the module version that built it:

          socket
          |> attach_hook(:filters, :handle_params, &apply_filters/3)
          |> assign(:formatter, fn value -> format(value) end)

      After a hot upgrade of the module, the page still holds the capture of
      the old version. The process is killed when the old code is purged, or
      raises `BadFunctionError` on the next event that calls the function. The
      user sees the page crash and reconnect, and loses what the page held.

      Keep a capture that resolves through the module by name,
      `&__MODULE__.apply_filters/3` or `&MyAppWeb.Filters.apply/3`, and make the
      function public. For an assign, keep the data and call the function where
      it is rendered or handled, or keep `{module, function, args}`.

      This check looks at `attach_hook`, at the values given to `assign`, and at
      the `dom_id:` option of `stream` and `stream_configure`. It does not see a
      function passed as an attribute inside a `~H` template, and it does not
      follow a function through a variable. `assign` given a `Plug.Conn` is
      reported too when the call is not qualified, a connection lives for one
      request, disable the check on that line.
      """
    ]

  alias CredoHotUpgrades.AST

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)
    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse(ast, issues, issue_meta) do
    case call(ast) do
      {:attach_hook, args} ->
        {ast, hook_issues(ast, args, issue_meta) ++ issues}

      {:assign, args} ->
        {ast, assign_issues(ast, args, issue_meta) ++ issues}

      {stream, args} when stream in [:stream, :stream_configure] ->
        {ast, stream_issues(ast, args, stream, issue_meta) ++ issues}

      nil ->
        {ast, issues}
    end
  end

  # A local call (`assign(...)`, also the right-hand side of a pipe) or one
  # qualified with a Phoenix module. `Plug.Conn.assign/3` is left alone.
  defp call({name, _, args})
       when name in [:attach_hook, :assign, :stream, :stream_configure] and is_list(args) do
    {name, args}
  end

  defp call({{:., _, [module, name]}, _, args})
       when name in [:attach_hook, :assign, :stream, :stream_configure] and is_list(args) do
    if AST.module_name(module) in [
         "Phoenix.LiveView",
         "Phoenix.Component",
         "LiveView",
         "Component"
       ] do
      {name, args}
    end
  end

  defp call(_), do: nil

  # attach_hook(socket, name, stage, fun), or piped without the socket
  defp hook_issues(ast, args, issue_meta) when length(args) in [3, 4] do
    if args |> List.last() |> AST.closure?() do
      [issue_for(issue_meta, ast, "attach_hook")]
    else
      []
    end
  end

  defp hook_issues(_ast, _args, _issue_meta), do: []

  # assign(socket, key, value), assign(socket, key: value) and assign(socket, %{key: value}),
  # each of them also piped without the socket: what is kept is always the last argument.
  defp assign_issues(ast, args, issue_meta) when length(args) in [1, 2, 3] do
    kept = List.last(args)

    cond do
      AST.closure?(kept) and length(args) > 1 -> [issue_for(issue_meta, ast, "assign")]
      closure_among_pairs?(kept) -> [issue_for(issue_meta, ast, "assign")]
      true -> []
    end
  end

  defp assign_issues(_ast, _args, _issue_meta), do: []

  defp stream_issues(ast, args, name, issue_meta) do
    options = List.last(args)

    if is_list(options) and Keyword.keyword?(options) and AST.closure?(options[:dom_id]) do
      [issue_for(issue_meta, ast, "#{name} dom_id:")]
    else
      []
    end
  end

  defp closure_among_pairs?({:%{}, _, pairs}) when is_list(pairs), do: closure_among_pairs?(pairs)

  defp closure_among_pairs?(pairs) when is_list(pairs) do
    Keyword.keyword?(pairs) and Enum.any?(pairs, fn {_key, value} -> AST.closure?(value) end)
  end

  defp closure_among_pairs?(_), do: false

  defp issue_for(issue_meta, ast, trigger) do
    format_issue(issue_meta,
      message:
        "A local function kept in the socket by #{trigger}. The page holds it for as long " <>
          "as it is open, and crashes after a hot upgrade replaces this module. Use " <>
          "&__MODULE__.name/arity with the function public, or keep data and call the " <>
          "function where it is used.",
      trigger: trigger,
      line_no: AST.line(ast)
    )
  end
end
