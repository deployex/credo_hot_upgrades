defmodule CredoHotUpgrades.Check.TelemetryLocalHandlerTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.TelemetryLocalHandler

  test "flags :telemetry.attach with a local capture" do
    source = """
    defmodule MyApp.Telemetry do
      def setup do
        :telemetry.attach("my-handler", [:my, :event], &handle_event/4, nil)
      end

      def handle_event(_, _, _, _), do: :ok
    end
    """

    assert ["telemetry.attach"] = triggers(TelemetryLocalHandler, source)
  end

  test "flags :telemetry.attach with an anonymous function" do
    source = """
    defmodule MyApp.Telemetry do
      def setup do
        :telemetry.attach("my-handler", [:my, :event], fn _, _, _, _ -> :ok end, nil)
      end
    end
    """

    assert ["telemetry.attach"] = triggers(TelemetryLocalHandler, source)
  end

  test "does not flag an exported capture" do
    source = """
    defmodule MyApp.Telemetry do
      def setup do
        :telemetry.attach("my-handler", [:my, :event], &MyApp.Telemetry.handle_event/4, nil)
      end

      def handle_event(_, _, _, _), do: :ok
    end
    """

    assert [] = issues(TelemetryLocalHandler, source)
  end

  test "does not flag a capture through __MODULE__, an Erlang module or a variable" do
    source = """
    defmodule MyApp.Telemetry do
      def setup(module) do
        :telemetry.attach("one", [:my, :event], &__MODULE__.handle_event/4, nil)
        :telemetry.attach("two", [:my, :event], &:my_handler.handle_event/4, nil)
        :telemetry.attach("three", [:my, :event], &module.handle_event/4, nil)
      end

      def handle_event(_, _, _, _), do: :ok
    end
    """

    assert [] = issues(TelemetryLocalHandler, source)
  end

  test "flags a capture that only wraps a call to another module" do
    source = """
    defmodule MyApp.Telemetry do
      def setup do
        :telemetry.attach("my-handler", [:my, :event], &MyApp.Handler.handle(&1, &2, &3, &4), nil)
      end
    end
    """

    assert ["telemetry.attach"] = triggers(TelemetryLocalHandler, source)
  end

  test "does not flag a capture of a Kernel function, and flags one of a Kernel macro" do
    source = """
    defmodule MyApp.Telemetry do
      def setup do
        :telemetry.attach("one", [:my, :event], &send/2, nil)
        :telemetry.attach("two", [:my, :event], &is_nil/1, nil)
      end
    end
    """

    assert ["telemetry.attach"] = triggers(TelemetryLocalHandler, source)
    assert [%{line_no: 4}] = issues(TelemetryLocalHandler, source)
  end

  test "flags :telemetry.attach_many through an alias, as: T" do
    source = """
    defmodule MyApp.Telemetry do
      alias :telemetry, as: T

      def setup do
        T.attach_many("my-handler", [[:my, :event]], &handle_event/4, nil)
      end

      def handle_event(_, _, _, _), do: :ok
    end
    """

    assert ["telemetry.attach_many"] = triggers(TelemetryLocalHandler, source)
  end
end
