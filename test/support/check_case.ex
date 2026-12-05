defmodule CredoHotUpgrades.CheckCase do
  @moduledoc """
  Runs a check against a literal source string and returns the issues it
  reports, the same way `mix credo` would, without going through the CLI.
  """

  defmacro __using__(_opts) do
    quote do
      use ExUnit.Case, async: true
      import CredoHotUpgrades.CheckCase
    end
  end

  def issues(check_mod, source) do
    source
    |> Credo.SourceFile.parse("nofilename")
    |> check_mod.run([])
  end

  def triggers(check_mod, source) do
    check_mod |> issues(source) |> Enum.map(& &1.trigger)
  end
end
