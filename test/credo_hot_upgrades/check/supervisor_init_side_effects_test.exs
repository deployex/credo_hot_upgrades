defmodule CredoHotUpgrades.Check.SupervisorInitSideEffectsTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.SupervisorInitSideEffects

  test "flags an ets:new in a supervisor's init/1" do
    source = """
    defmodule MyApp.Supervisor do
      use Supervisor

      def init(_args) do
        :ets.new(:my_table, [:named_table, :public])
        Supervisor.init([], strategy: :one_for_one)
      end
    end
    """

    assert ["ets.new"] = triggers(SupervisorInitSideEffects, source)
  end

  test "flags Application.put_env in a supervisor's init/1" do
    source = """
    defmodule MyApp.Supervisor do
      use Supervisor

      def init(_args) do
        Application.put_env(:my_app, :ready, true)
        Supervisor.init([], strategy: :one_for_one)
      end
    end
    """

    assert ["Application.put_env"] = triggers(SupervisorInitSideEffects, source)
  end

  test "does not flag a supervisor's init/1 with no side effects" do
    source = """
    defmodule MyApp.Supervisor do
      use Supervisor

      def init(_args) do
        Supervisor.init([MyApp.Worker], strategy: :one_for_one)
      end
    end
    """

    assert [] = issues(SupervisorInitSideEffects, source)
  end

  test "does not flag the same side effect outside a Supervisor module" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_args) do
        :ets.new(:my_table, [:named_table, :public])
        {:ok, %{}}
      end
    end
    """

    assert [] = issues(SupervisorInitSideEffects, source)
  end

  test "looks at an init/1 that has a rescue block" do
    source = """
    defmodule MyApp.Supervisor do
      use Supervisor

      def init(_opts) do
        :ets.new(:rates, [:named_table])
        Supervisor.init([], strategy: :one_for_one)
      rescue
        _error -> :ignore
      end
    end
    """

    assert ["ets.new"] = triggers(SupervisorInitSideEffects, source)
  end

  test "flags :ets.new through an alias, as: E" do
    source = """
    defmodule MyApp.Supervisor do
      use Supervisor
      alias :ets, as: E

      def init(_args) do
        E.new(:my_table, [:named_table, :public])
        Supervisor.init([], strategy: :one_for_one)
      end
    end
    """

    assert ["ets.new"] = triggers(SupervisorInitSideEffects, source)
  end
end
