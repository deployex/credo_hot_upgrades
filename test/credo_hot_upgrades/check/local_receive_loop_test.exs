defmodule CredoHotUpgrades.Check.LocalReceiveLoopTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.LocalReceiveLoop

  test "flags a loop that calls itself by its bare name" do
    source = """
    defmodule MyApp.Worker do
      defp loop(state) do
        receive do
          msg -> loop(handle(msg, state))
        end
      end

      defp handle(_msg, state), do: state
    end
    """

    assert ["loop"] = triggers(LocalReceiveLoop, source)
  end

  test "does not flag a loop that re-enters through the module" do
    source = """
    defmodule MyApp.Worker do
      defp loop(state) do
        receive do
          msg -> __MODULE__.loop(handle(msg, state))
        end
      end

      defp handle(_msg, state), do: state
    end
    """

    assert [] = issues(LocalReceiveLoop, source)
  end

  test "does not flag a GenServer" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(state), do: {:ok, state}
      def handle_info(_msg, state), do: {:noreply, state}
    end
    """

    assert [] = issues(LocalReceiveLoop, source)
  end

  test "looks at a loop that has an after block of its own" do
    source = """
    defmodule MyApp.Listener do
      def loop(state) do
        receive do
          message -> loop([message | state])
        end
      after
        cleanup()
      end

      defp cleanup, do: :ok
    end
    """

    assert ["loop"] = triggers(LocalReceiveLoop, source)
  end
end
