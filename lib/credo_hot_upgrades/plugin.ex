defmodule CredoHotUpgrades.Plugin do
  @moduledoc """
  Registers every `CredoHotUpgrades` check with Credo.

  Add it to the `plugins` of your `.credo.exs`:

      %{
        configs: [
          %{
            name: "default",
            plugins: [{CredoHotUpgrades.Plugin, []}]
          }
        ]
      }

  New checks arrive with a `credo_hot_upgrades` upgrade, there is no list to
  maintain by hand. Turn one off the way you would any Credo check:

      checks: %{disabled: [{CredoHotUpgrades.Check.NoNif, []}]}
  """

  @config_path Path.join(__DIR__, "../../priv/default.credo.exs")
  @external_resource @config_path
  @config_file File.read!(@config_path)

  import Credo.Plugin

  def init(exec) do
    register_default_config(exec, @config_file)
  end
end
