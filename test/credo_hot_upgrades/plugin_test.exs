defmodule CredoHotUpgrades.PluginTest do
  use ExUnit.Case, async: true

  {config, _bindings} = Code.eval_file("priv/default.credo.exs")
  @registered config.configs |> hd() |> Map.fetch!(:checks)

  test "every check of the package is in the default configuration" do
    {:ok, modules} = :application.get_key(:credo_hot_upgrades, :modules)

    checks =
      Enum.filter(
        modules,
        &String.starts_with?(Atom.to_string(&1), "Elixir.CredoHotUpgrades.Check.")
      )

    assert Enum.sort(checks) == @registered |> Enum.map(&elem(&1, 0)) |> Enum.sort()
  end

  test "every check has an id of its own" do
    ids = Enum.map(@registered, fn {check, _params} -> check.id() end)

    assert ids == Enum.uniq(ids)
  end

  test "every check leaves test files out, in a project and in an umbrella" do
    for {check, params} <- @registered do
      assert [pattern] = params[:files][:excluded], "#{inspect(check)} has no excluded files"

      assert "test/my_app_test.exs" =~ pattern
      assert "apps/web/test/web_test.exs" =~ pattern
      refute "lib/my_app/latest/report.ex" =~ pattern
      refute "lib/my_app/test_helpers.ex" =~ pattern
    end
  end

  test "every message says what to do, not only what is wrong" do
    for {check, _params} <- @registered do
      source = File.read!(check.module_info(:compile)[:source])

      messages =
        ~r/message:\s*((?:"[^"]*"(?:\s*<>\s*)?)+)/
        |> Regex.scan(source, capture: :all_but_first)
        |> List.flatten()

      assert messages != [], "#{inspect(check)} has no message"

      for message <- messages do
        assert message =~ ~r/(Do |Keep |Pass |Use |Read |Make |Define |Attach |Deploy |call )/,
               "the message of #{inspect(check)} gives no fix: #{message}"
      end
    end
  end

  describe "with a project that lists its own enabled checks" do
    alias CredoHotUpgrades.Check.NoNif
    alias CredoHotUpgrades.Check.OnLoad
    alias CredoHotUpgrades.Plugin.AddChecks

    defp names(checks), do: checks |> Enum.map(&elem(&1, 0)) |> Enum.sort()

    defp checks_after(checks) do
      %Credo.Execution{checks: checks} |> AddChecks.call([]) |> Map.fetch!(:checks)
    end

    test "adds every check the project does not name" do
      project = [{Credo.Check.Readability.ModuleDoc, []}]

      assert %{enabled: enabled} = checks_after(%{enabled: project, disabled: []})

      assert hd(enabled) == {Credo.Check.Readability.ModuleDoc, []}
      assert names(tl(enabled)) == names(@registered)
      assert Enum.all?(tl(enabled), fn {_check, params} -> params[:files][:excluded] != [] end)
    end

    test "leaves alone a check the project switched off or gave its own parameters" do
      project = [{NoNif, false}, {OnLoad, files: %{excluded: []}}]

      assert %{enabled: enabled} = checks_after(%{enabled: project, disabled: []})

      assert {NoNif, false} in enabled
      assert {OnLoad, files: %{excluded: []}} in enabled
      assert length(enabled) == length(@registered)
    end

    test "leaves alone a check the project disabled" do
      assert %{enabled: enabled, disabled: [{NoNif, []}]} =
               checks_after(%{enabled: [], disabled: [{NoNif, []}]})

      refute Enum.any?(enabled, &(elem(&1, 0) == NoNif))
      assert length(enabled) == length(@registered) - 1
    end

    test "does nothing to a configuration that is not resolved" do
      assert %Credo.Execution{checks: nil} = AddChecks.call(%Credo.Execution{checks: nil}, [])
    end
  end
end
