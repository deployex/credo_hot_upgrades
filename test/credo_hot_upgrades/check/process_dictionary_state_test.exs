defmodule CredoHotUpgrades.Check.ProcessDictionaryStateTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.ProcessDictionaryState

  test "flags Process.put in a GenServer's init/1" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts) do
        Process.put(:config, %{})
        {:ok, %{}}
      end
    end
    """

    assert ["Process.put"] = triggers(ProcessDictionaryState, source)
  end

  test "flags Process.put in handle_call/3" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, %{}}

      def handle_call(:bump, _from, state) do
        Process.put(:count, 1)
        {:reply, :ok, state}
      end
    end
    """

    assert ["Process.put"] = triggers(ProcessDictionaryState, source)
  end

  test "does not flag Process.put outside a GenServer" do
    source = """
    defmodule MyApp.Plain do
      def init(_opts) do
        Process.put(:config, %{})
        :ok
      end
    end
    """

    assert [] = issues(ProcessDictionaryState, source)
  end

  test "does not flag a GenServer with no process dictionary use" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, %{}}
    end
    """

    assert [] = issues(ProcessDictionaryState, source)
  end

  test "flags Process.put through an alias, as: P" do
    source = """
    defmodule MyApp.Worker do
      use GenServer
      alias Process, as: P

      def init(_opts), do: {:ok, %{}}

      def handle_call(:bump, _from, state) do
        P.put(:count, 1)
        {:reply, :ok, state}
      end
    end
    """

    assert ["Process.put"] = triggers(ProcessDictionaryState, source)
  end

  test "looks at a callback that has a rescue block" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts) do
        Process.put(:started_at, System.monotonic_time())
        {:ok, %{}}
      rescue
        _error -> :ignore
      end
    end
    """

    assert ["Process.put"] = triggers(ProcessDictionaryState, source)
  end
end
