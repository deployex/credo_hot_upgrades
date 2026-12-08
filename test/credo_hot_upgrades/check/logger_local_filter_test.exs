defmodule CredoHotUpgrades.Check.LoggerLocalFilterTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.LoggerLocalFilter

  test "flags :logger.add_primary_filter with a local capture" do
    source = """
    defmodule MyApp.LogFilters do
      def setup do
        :logger.add_primary_filter(:health, {&drop_health/2, []})
      end

      def drop_health(log, _), do: log
    end
    """

    assert ["logger.add_primary_filter"] = triggers(LoggerLocalFilter, source)
  end

  test "flags :logger.add_handler_filter with an anonymous function" do
    source = """
    defmodule MyApp.LogFilters do
      def setup do
        :logger.add_handler_filter(:default, :health, {fn log, _ -> log end, []})
      end
    end
    """

    assert ["logger.add_handler_filter"] = triggers(LoggerLocalFilter, source)
  end

  test "does not flag an exported capture" do
    source = """
    defmodule MyApp.LogFilters do
      def setup do
        :logger.add_primary_filter(:health, {&MyApp.LogFilters.drop_health/2, []})
      end

      def drop_health(log, _), do: log
    end
    """

    assert [] = issues(LoggerLocalFilter, source)
  end

  test "flags :logger.add_primary_filter through an alias, as: L" do
    source = """
    defmodule MyApp.LogFilters do
      alias :logger, as: L

      def setup do
        L.add_primary_filter(:health, {&drop_health/2, []})
      end

      def drop_health(log, _), do: log
    end
    """

    assert ["logger.add_primary_filter"] = triggers(LoggerLocalFilter, source)
  end
end
