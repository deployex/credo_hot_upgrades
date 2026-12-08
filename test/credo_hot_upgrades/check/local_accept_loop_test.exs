defmodule CredoHotUpgrades.Check.LocalAcceptLoopTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.LocalAcceptLoop

  test "flags an accept loop that calls itself by its bare name" do
    source = """
    defmodule MyApp.Listener do
      defp accept_loop(listen) do
        {:ok, socket} = :gen_tcp.accept(listen)
        serve(socket)
        accept_loop(listen)
      end

      defp serve(_socket), do: :ok
    end
    """

    assert ["accept_loop"] = triggers(LocalAcceptLoop, source)
  end

  test "does not flag an accept loop that re-enters through the module" do
    source = """
    defmodule MyApp.Listener do
      defp accept_loop(listen) do
        {:ok, socket} = :gen_tcp.accept(listen)
        serve(socket)
        __MODULE__.accept_loop(listen)
      end

      defp serve(_socket), do: :ok
    end
    """

    assert [] = issues(LocalAcceptLoop, source)
  end

  test "does not flag a plain recursive function with no accept call" do
    source = """
    defmodule MyApp.Math do
      defp sum([], acc), do: acc
      defp sum([h | t], acc), do: sum(t, acc + h)
    end
    """

    assert [] = issues(LocalAcceptLoop, source)
  end

  test "does not crash on a remote call through __MODULE__.Sub" do
    source = """
    defmodule MyApp.Terminal do
      def new(attrs), do: __MODULE__.Supervisor.new(attrs)
    end
    """

    assert [] = issues(LocalAcceptLoop, source)
  end

  test "flags an accept loop through an alias, as: TCP" do
    source = """
    defmodule MyApp.Listener do
      alias :gen_tcp, as: TCP

      defp accept_loop(listen) do
        {:ok, socket} = TCP.accept(listen)
        serve(socket)
        accept_loop(listen)
      end

      defp serve(_socket), do: :ok
    end
    """

    assert ["accept_loop"] = triggers(LocalAcceptLoop, source)
  end
end
