defmodule CredoHotUpgrades.Check.CompileTimeEnvTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.CompileTimeEnv

  test "flags Application.get_env read into a module attribute" do
    source = """
    defmodule MyApp.Config do
      @url Application.get_env(:my_app, :url)

      def url, do: @url
    end
    """

    assert ["@url"] = triggers(CompileTimeEnv, source)
  end

  test "flags System.get_env read into a module attribute" do
    source = """
    defmodule MyApp.Config do
      @url System.get_env("APP_URL")

      def url, do: @url
    end
    """

    assert ["@url"] = triggers(CompileTimeEnv, source)
  end

  test "does not flag Application.compile_env" do
    source = """
    defmodule MyApp.Config do
      @url Application.compile_env(:my_app, :url)

      def url, do: @url
    end
    """

    assert [] = issues(CompileTimeEnv, source)
  end

  test "does not flag a plain literal attribute" do
    source = """
    defmodule MyApp.Config do
      @url "https://example.com"

      def url, do: @url
    end
    """

    assert [] = issues(CompileTimeEnv, source)
  end

  test "does not crash on a typespec through __MODULE__.Sub" do
    source = """
    defmodule MyApp.Config do
      @type t :: %__MODULE__{options: __MODULE__.Options.t() | nil}
    end
    """

    assert [] = issues(CompileTimeEnv, source)
  end

  test "flags Application.get_env through an alias, as: App" do
    source = """
    defmodule MyApp.Config do
      alias Application, as: App
      @url App.get_env(:my_app, :url)

      def url, do: @url
    end
    """

    assert ["@url"] = triggers(CompileTimeEnv, source)
  end
end
