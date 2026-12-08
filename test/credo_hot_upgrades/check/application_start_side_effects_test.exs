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

  test "flags a call whose result is not used, to a module or to a local function" do
    source = """
    defmodule MyApp.Application do
      use Application

      def start(_type, _args) do
        MyApp.Instrumentation.setup(adapter: :bandit)
        :ok = attach_handlers()
        children = [MyApp.Worker]
        Supervisor.start_link(children, strategy: :one_for_one)
      end

      defp attach_handlers, do: :ok
    end
    """

    assert ["MyApp.Instrumentation.setup", "attach_handlers"] =
             ApplicationStartSideEffects |> triggers(source) |> Enum.sort()
  end

  test "reports a listed side effect once, not a second time as an unused call" do
    source = """
    defmodule MyApp.Application do
      use Application

      def start(_type, _args) do
        :telemetry.attach("id", [:my, :event], &MyApp.Handler.handle/4, nil)
        Supervisor.start_link([], strategy: :one_for_one)
      end
    end
    """

    assert ["telemetry.attach"] = triggers(ApplicationStartSideEffects, source)
  end

  test "does not flag a call whose result is kept, a Logger call, or the last expression" do
    source = """
    defmodule MyApp.Application do
      use Application
      require Logger

      def start(_type, _args) do
        Logger.info("starting")
        topologies = Application.get_env(:my_app, :topologies, [])
        {:ok, _pid} = result = start_extra(topologies)
        children = if result, do: [MyApp.Worker], else: []

        if topologies == [] do
          Logger.warning("no topology")
        end

        Supervisor.start_link(children, strategy: :one_for_one)
      end

      defp start_extra(_), do: {:ok, self()}
    end
    """

    assert [] = issues(ApplicationStartSideEffects, source)
  end

  test "leaves alone the modules named in the allowed parameter" do
    source = """
    defmodule MyApp.Application do
      use Application

      def start(_type, _args) do
        MyApp.Banner.print()
        Supervisor.start_link([], strategy: :one_for_one)
      end
    end
    """

    assert ["MyApp.Banner.print"] = triggers(ApplicationStartSideEffects, source)

    assert [] =
             source
             |> Credo.SourceFile.parse("nofilename")
             |> ApplicationStartSideEffects.run(allowed: ["MyApp.Banner"])
  end

  test "looks at a start/2 that has a rescue block" do
    source = """
    defmodule MyApp.Application do
      use Application

      def start(_type, _args) do
        :ets.new(:rates, [:named_table])
        MyApp.Instrumentation.setup()
        Supervisor.start_link([], strategy: :one_for_one)
      rescue
        error -> {:error, error}
      end
    end
    """

    assert ["MyApp.Instrumentation.setup", "ets.new"] =
             ApplicationStartSideEffects |> triggers(source) |> Enum.sort()
  end

  test "flags :ets.new through an alias, as: E" do
    source = """
    defmodule MyApp.Application do
      use Application
      alias :ets, as: E

      def start(_type, _args) do
        E.new(:rates, [:named_table, :public])
        Supervisor.start_link([], strategy: :one_for_one)
      end
    end
    """

    assert ["ets.new"] = triggers(ApplicationStartSideEffects, source)
  end
end
