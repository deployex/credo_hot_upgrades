defmodule CredoHotUpgrades.Check.ClosureInOptionsTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.ClosureInOptions

  test "flags {Task, fn} in a children list" do
    source = """
    defmodule MyApp.Supervisor do
      def children do
        [{Task, fn -> warm_cache() end}]
      end

      defp warm_cache, do: :ok
    end
    """

    assert ["{Task, fn}"] = triggers(ClosureInOptions, source)
  end

  test "flags a closure under a known option key" do
    source = """
    defmodule MyApp.Repo do
      def config do
        [configure: fn opts -> opts end]
      end
    end
    """

    assert ["configure:"] = triggers(ClosureInOptions, source)
  end

  test "flags tag_values: with a local capture" do
    source = """
    defmodule MyApp.Telemetry do
      def reporter_options do
        [tag_values: &tags/1]
      end

      defp tags(meta), do: meta
    end
    """

    assert ["tag_values:"] = triggers(ClosureInOptions, source)
  end

  test "does not flag {MyApp.Cache, :warm, []}" do
    source = """
    defmodule MyApp.Supervisor do
      def children do
        [{MyApp.Cache, :warm, []}]
      end
    end
    """

    assert [] = issues(ClosureInOptions, source)
  end

  test "does not flag an exported capture under a known option key" do
    source = """
    defmodule MyApp.Telemetry do
      def reporter_options do
        [tag_values: &MyApp.Telemetry.tags/1]
      end
    end
    """

    assert [] = issues(ClosureInOptions, source)
  end

  test "flags {Task, fn} through an alias, as: T" do
    source = """
    defmodule MyApp.Supervisor do
      alias Task, as: T

      def children do
        [{T, fn -> warm_cache() end}]
      end

      defp warm_cache, do: :ok
    end
    """

    assert ["{Task, fn}"] = triggers(ClosureInOptions, source)
  end
end
