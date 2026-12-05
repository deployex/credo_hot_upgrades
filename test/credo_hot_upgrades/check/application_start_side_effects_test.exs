defmodule CredoHotUpgrades.Check.ApplicationStartSideEffectsTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.ApplicationStartSideEffects

  test "flags an ets:new in Application.start/2" do
    source = """
    defmodule MyApp.Application do
      use Application

      def start(_type, _args) do
        :ets.new(:rates, [:named_table, :public])
        Supervisor.start_link([], strategy: :one_for_one)
      end
    end
    """

    assert ["ets.new"] = triggers(ApplicationStartSideEffects, source)
  end

  test "does not flag start/2 with no side effects" do
    source = """
    defmodule MyApp.Application do
      use Application

      def start(_type, _args) do
        Supervisor.start_link([MyApp.Worker], strategy: :one_for_one)
      end
    end
    """

    assert [] = issues(ApplicationStartSideEffects, source)
  end

  test "does not flag the same side effect outside an Application module" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def start(_type, _args) do
        :ets.new(:rates, [:named_table, :public])
      end
    end
    """

    assert [] = issues(ApplicationStartSideEffects, source)
  end
end
