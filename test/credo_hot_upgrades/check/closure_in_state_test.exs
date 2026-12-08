defmodule CredoHotUpgrades.Check.ClosureInStateTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.ClosureInState

  test "flags a closure kept in the state init/1 returns" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, %{on_done: fn r -> notify(r) end}}

      defp notify(_r), do: :ok
    end
    """

    assert ["on_done:"] = triggers(ClosureInState, source)
  end

  test "flags a local capture kept in the state handle_cast/2 returns" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, %{}}

      def handle_cast({:watch, _f}, s) do
        {:noreply, %{s | cb: &helper/1}}
      end

      defp helper(x), do: x
    end
    """

    assert ["cb:"] = triggers(ClosureInState, source)
  end

  test "flags a closure kept in :ets.insert" do
    source = """
    defmodule MyApp.Jobs do
      def schedule(id) do
        :ets.insert(:jobs, {id, fn -> run() end})
      end

      defp run, do: :ok
    end
    """

    assert ["ets.insert"] = triggers(ClosureInState, source)
  end

  test "flags a closure kept in Process.put" do
    source = """
    defmodule MyApp.Plain do
      def remember(f) do
        Process.put(:cb, fn -> f.() end)
      end
    end
    """

    assert ["Process.put"] = triggers(ClosureInState, source)
  end

  test "flags a closure sent in a message" do
    source = """
    defmodule MyApp.Plain do
      def schedule(pid) do
        send(pid, {:finished, fn -> cleanup() end})
      end

      defp cleanup, do: :ok
    end
    """

    assert ["send"] = triggers(ClosureInState, source)
  end

  test "flags a local capture passed to GenServer.cast/2" do
    source = """
    defmodule MyApp.Plain do
      def notify(pid) do
        GenServer.cast(pid, {:callback, &helper/0})
      end

      defp helper, do: :ok
    end
    """

    assert ["GenServer.cast"] = triggers(ClosureInState, source)
  end

  test "does not flag a closure used on the spot" do
    source = """
    defmodule MyApp.Worker do
      def totals(entries) do
        Enum.filter(entries, fn entry -> entry.status == :running end)
      end
    end
    """

    assert [] = issues(ClosureInState, source)
  end

  test "does not flag an external capture kept in state" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, %{on_done: &MyApp.Notifier.notify/1}}
    end
    """

    assert [] = issues(ClosureInState, source)
  end

  test "does not flag an MFA tuple kept in state" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, %{on_done: {MyApp.Notifier, :notify}}}
    end
    """

    assert [] = issues(ClosureInState, source)
  end

  test "does not flag a function that a call uses while the value is built" do
    source = """
    defmodule MyApp.Cache do
      def load(rows, pid) do
        :persistent_term.put(:rows, Enum.map(rows, &normalize/1))
        :ets.insert(:table, {:names, Enum.filter(rows, fn row -> row.name end)})
        send(pid, {:done, Enum.count(rows, &valid?/1)})
      end

      defp normalize(row), do: row
      defp valid?(_row), do: true
    end
    """

    assert [] = issues(ClosureInState, source)
  end

  test "does not crash on a remote call through __MODULE__.Sub" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, %{sup: __MODULE__.Supervisor.new(self())}}
    end
    """

    assert [] = issues(ClosureInState, source)
  end

  test "flags a function kept inside nested data" do
    source = """
    defmodule MyApp.Cache do
      def load do
        :persistent_term.put(:handlers, [{:created, %{run: &created/1}}])
        :ets.insert(:table, {:hook, %MyApp.Hook{run: fn -> :ok end}})
      end

      defp created(_), do: :ok
    end
    """

    assert ["ets.insert", "persistent_term.put"] =
             ClosureInState |> triggers(source) |> Enum.sort()
  end

  test "looks at a callback that has a rescue block" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts) do
        {:ok, %{on_done: fn -> :ok end}}
      rescue
        _error -> :ignore
      end
    end
    """

    assert ["on_done:"] = triggers(ClosureInState, source)
  end

  test "flags a function in a state that is a tuple or a list" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, {fn value -> value end, 0}}

      def handle_call(:next, _from, {_callback, count}) do
        {:reply, count, [&advance/1, count + 1]}
      end

      def handle_info(:tick, state), do: {:noreply, {:ticking, {&advance/1, state}}, 1_000}

      defp advance(count), do: count + 1
    end
    """

    assert ["state", "state", "state"] = triggers(ClosureInState, source)
  end

  test "does not flag a tuple that is not the state, and names the key of a map inside one" do
    source = """
    defmodule MyApp.Worker do
      use GenServer

      def init(_opts), do: {:ok, {%{on_done: fn -> :ok end}, 0}}

      def handle_call(:run, _from, state) do
        {:reply, {:ok, Enum.map(state, &to_string/1)}, state}
      end
    end
    """

    assert ["on_done:"] = triggers(ClosureInState, source)
  end

  test "does not flag a closure in a map built mid-body for local use" do
    source = """
    defmodule MyApp.Watchdog do
      use GenServer

      def handle_info(:check, s) do
        resource = %{owner: :app, restart: fn percent -> restart(percent) end}
        check_level(resource)
        {:noreply, s}
      end

      defp check_level(_resource), do: :ok
      defp restart(_percent), do: :ok
    end
    """

    assert [] = issues(ClosureInState, source)
  end

  test "flags a closure kept with :ets.insert through an alias, as: E" do
    source = """
    defmodule MyApp.Worker do
      use GenServer
      alias :ets, as: E

      def init(_opts), do: {:ok, %{}}

      def handle_cast(:watch, state) do
        E.insert(:jobs, {1, fn -> :run end})
        {:noreply, state}
      end
    end
    """

    assert ["ets.insert"] = triggers(ClosureInState, source)
  end
end
