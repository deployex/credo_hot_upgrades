defmodule CredoHotUpgrades.ASTTest do
  use ExUnit.Case, async: true

  alias CredoHotUpgrades.AST

  defp aliases_for(source) do
    source |> Code.string_to_quoted!() |> AST.aliases()
  end

  describe "aliases/1" do
    test "maps a plain alias to its last segment" do
      assert %{"Bar" => "Foo.Bar"} = aliases_for("alias Foo.Bar")
    end

    test "maps alias ... as: to the given name" do
      assert %{"P" => "Process"} = aliases_for("alias Process, as: P")
    end

    test "maps an atom module aliased with as:" do
      assert %{"T" => "telemetry"} = aliases_for("alias :telemetry, as: T")
    end

    test "maps every name in a multi-alias" do
      assert %{"Bar" => "Foo.Bar", "Baz" => "Foo.Baz"} = aliases_for("alias Foo.{Bar, Baz}")
    end

    test "returns an empty map for a file with no alias" do
      assert aliases_for("1 + 1") == %{}
    end
  end

  describe "module_name/2" do
    test "resolves a single-part reference through the alias table" do
      aliases = %{"P" => "Process"}
      ast = quote do: P

      assert AST.module_name(ast, aliases) == "Process"
    end

    test "falls back to the plain name when there is no alias for it" do
      ast = quote do: Process

      assert AST.module_name(ast, %{}) == "Process"
    end

    test "leaves a multi-part reference alone" do
      aliases = %{"Bar" => "Foo.Bar"}
      ast = quote do: Bar.Sub

      assert AST.module_name(ast, aliases) == "Bar.Sub"
    end

    test "leaves an atom alone" do
      assert AST.module_name(:erlang, %{"E" => "erlang"}) == "erlang"
    end
  end
end
