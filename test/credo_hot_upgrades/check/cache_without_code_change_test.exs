defmodule CredoHotUpgrades.Check.CacheWithoutCodeChangeTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.CacheWithoutCodeChange

  test "flags a GenServer that fills a persistent_term and has no code_change/3" do
    source = """
    defmodule MyApp.Cache do
      use GenServer

      def init(_), do: {:ok, %{}, {:continue, :load}}

      def handle_continue(:load, state) do
        :persistent_term.put({__MODULE__, :all}, %{users: []})
        {:noreply, state}
      end
    end
    """

    assert [":persistent_term.put"] = triggers(CacheWithoutCodeChange, source)
  end

  test "flags a GenServer that fills an ETS table, once for the module" do
    source = """
    defmodule MyApp.Rates do
      use GenServer

      def init(_) do
        :ets.new(:rates, [:named_table])
        {:ok, %{}}
      end

      def handle_info(:refresh, state) do
        :ets.insert(:rates, {:usd, 1.0})
        :ets.insert(:rates, {:eur, 0.9})
        {:noreply, state}
      end
    end
    """

    assert [":ets.insert"] = triggers(CacheWithoutCodeChange, source)
  end

  test "does not flag a GenServer that defines code_change/3" do
    source = """
    defmodule MyApp.Cache do
      use GenServer

      def init(_), do: {:ok, %{}}

      def handle_info(:refresh, state) do
        :persistent_term.put({__MODULE__, :all}, build())
        {:noreply, state}
      end

      def code_change(_old_vsn, state, _extra) do
        :persistent_term.put({__MODULE__, :all}, build())
        {:ok, state}
      end

      defp build, do: %{users: []}
    end
    """

    assert [] = issues(CacheWithoutCodeChange, source)
  end

  test "does not flag a module that is not a GenServer, or a GenServer without a cache" do
    source = """
    defmodule MyApp.Flags do
      def drain, do: :persistent_term.put(:draining, true)
    end

    defmodule MyApp.Worker do
      use GenServer

      def init(_), do: {:ok, %{}}
    end
    """

    assert [] = issues(CacheWithoutCodeChange, source)
  end

  test "does not crash on a call through __MODULE__.Sub" do
    source = """
    defmodule MyApp.Terminal do
      use GenServer

      def init(attrs) do
        :ets.insert(:terminals, {:options, __MODULE__.Options.build(attrs)})
        {:ok, __MODULE__.State.new(attrs)}
      end
    end
    """

    assert [":ets.insert"] = triggers(CacheWithoutCodeChange, source)
  end

  test "flags a persistent_term write through an alias, as: PT" do
    source = """
    defmodule MyApp.Cache do
      use GenServer
      alias :persistent_term, as: PT

      def init(_), do: {:ok, %{}, {:continue, :load}}

      def handle_continue(:load, state) do
        PT.put({__MODULE__, :all}, %{users: []})
        {:noreply, state}
      end
    end
    """

    assert [":persistent_term.put"] = triggers(CacheWithoutCodeChange, source)
  end
end
