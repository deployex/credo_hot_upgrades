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
end
