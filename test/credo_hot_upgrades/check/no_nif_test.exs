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

  test "flags a module that loads its NIF through Rustler or Zig" do
    source = """
    defmodule MyApp.Native do
      use Rustler, otp_app: :my_app, crate: "native"

      def add(_a, _b), do: :erlang.nif_error(:nif_not_loaded)
    end

    defmodule MyApp.Fast do
      use Zig, otp_app: :my_app
    end
    """

    assert ["use Rustler", "use Zig"] = NoNif |> triggers(source) |> Enum.sort()
  end

  test "flags :erlang.load_nif through an alias, as: E" do
    source = """
    defmodule MyApp.Native do
      alias :erlang, as: E
      @on_load :load_nif

      def load_nif do
        E.load_nif('./priv/native', 0)
      end
    end
    """

    assert ["load_nif"] = triggers(NoNif, source)
  end
end
