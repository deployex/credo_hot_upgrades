defmodule CredoHotUpgrades.Check.OnLoadTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.OnLoad

  test "flags @on_load" do
    source = """
    defmodule MyApp.Cache do
      @on_load :warm
      def warm, do: :ok
    end
    """

    assert ["on_load"] = triggers(OnLoad, source)
  end

  test "does not flag a module with no on_load" do
    source = """
    defmodule MyApp.Plain do
      def hello, do: :world
    end
    """

    assert [] = issues(OnLoad, source)
  end
end
