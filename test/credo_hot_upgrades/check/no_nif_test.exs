defmodule CredoHotUpgrades.Check.NoNifTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.NoNif

  test "flags a module that loads a NIF" do
    source = """
    defmodule MyApp.Native do
      @on_load :load_nif

      def load_nif do
        :erlang.load_nif('./priv/native', 0)
      end
    end
    """

    assert ["load_nif"] = triggers(NoNif, source)
  end

  test "does not flag a module with no NIF" do
    source = """
    defmodule MyApp.Plain do
      def hello, do: :world
    end
    """

    assert [] = issues(NoNif, source)
  end
end
