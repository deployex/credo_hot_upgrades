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
end
