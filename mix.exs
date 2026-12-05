defmodule CredoHotUpgrades.MixProject do
  use Mix.Project

  @version "1.0.0"
  @source_url "https://github.com/deployex/credo_hot_upgrades"

  def project do
    [
      app: :credo_hot_upgrades,
      version: @version,
      elixir: "~> 1.14",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: aliases(),
      deps: deps(),
      description: description(),
      package: package(),
      name: "CredoHotUpgrades",
      source_url: @source_url,
      docs: docs()
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp aliases do
    [
      release: [
        "cmd git tag v#{@version} -f",
        "cmd git push",
        "cmd git push --tags",
        "hex.publish --yes"
      ]
    ]
  end

  defp deps do
    [
      {:credo, "~> 1.7"},
      {:ex_doc, "~> 0.31", only: :dev, runtime: false}
    ]
  end

  defp description do
    "Credo rules that catch Elixir code that cannot survive a BEAM hot code upgrade: " <>
      "closures that outlive the module that built them, processes that never re-enter " <>
      "their loop through the module, side effects that run a second time, and the rest " <>
      "of the patterns documented in deployex/beam-hotupgrades."
  end

  defp package do
    [
      files: ~w(lib priv .formatter.exs mix.exs README.md LICENSE CHANGELOG.md usage-rules.md),
      licenses: ["MIT"],
      links: %{
        "GitHub" => @source_url,
        "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"
      }
    ]
  end

  defp docs do
    [
      main: "readme",
      extras: ["README.md", "usage-rules.md", "CHANGELOG.md", "LICENSE"]
    ]
  end
end
