defmodule CredoHotUpgrades.Plugin.AddChecks do
  @moduledoc false

  # Credo merges what a plugin registers with the configuration of the project,
  # and a project that has `checks: %{enabled: [...]}` replaces the whole list:
  # the checks of the plugin are gone, with nothing to say so. That is the file
  # `mix credo.gen.config` writes, so most projects have it.
  #
  # This runs once the configuration is resolved, and adds each check of the
  # package that the project names neither in `enabled` nor in `disabled`.

  use Credo.Execution.Task

  @config_path Path.join(__DIR__, "../../../priv/default.credo.exs")
  @external_resource @config_path
  @config_file File.read!(@config_path)

  def call(%Credo.Execution{checks: %{enabled: enabled} = checks} = exec, _opts) do
    named = for entry <- enabled ++ Map.get(checks, :disabled, []), do: elem(entry, 0)
    missing = for {check, _params} = entry <- defaults(), check not in named, do: entry

    %{exec | checks: %{checks | enabled: enabled ++ missing}}
  end

  def call(exec, _opts), do: exec

  # Read when it runs, not when it compiles: the configuration holds a regex, which
  # a module attribute cannot keep on every version of Erlang.
  defp defaults do
    {config, _bindings} = Code.eval_string(@config_file)
    config.configs |> hd() |> Map.fetch!(:checks)
  end
end
