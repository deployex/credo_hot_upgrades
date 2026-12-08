defmodule CredoHotUpgrades.Check.CompileTimeDefaultTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.CompileTimeDefault

  test "flags a remote call kept as a defstruct default" do
    source = """
    defmodule MyApp.Event do
      defstruct created_at: DateTime.utc_now()
    end
    """

    assert ["defstruct created_at:"] = triggers(CompileTimeDefault, source)
  end

  test "flags a local call kept as a defstruct default" do
    source = """
    defmodule MyApp.Record do
      defstruct id: generate_id()

      defp generate_id, do: System.unique_integer()
    end
    """

    assert ["defstruct id:"] = triggers(CompileTimeDefault, source)
  end

  test "does not flag a literal, a variable or an attribute ref in defstruct" do
    source = """
    defmodule MyApp.Config do
      @default_name "anon"

      defstruct [:id, name: @default_name, retries: 0, tags: []]
    end
    """

    assert [] = issues(CompileTimeDefault, source)
  end

  test "does not flag :timer.seconds/minutes/hours/hms as a defstruct default" do
    source = """
    defmodule MyApp.Config do
      defstruct period_ms: :timer.seconds(10),
                min_ready_ms: :timer.minutes(1),
                max_age_ms: :timer.hours(1),
                window_ms: :timer.hms(0, 1, 30)
    end
    """

    assert [] = issues(CompileTimeDefault, source)
  end

  test "does not flag :timer.seconds/1 reached through an alias, as: T" do
    source = """
    defmodule MyApp.Config do
      alias :timer, as: T

      defstruct period_ms: T.seconds(10)
    end
    """

    assert [] = issues(CompileTimeDefault, source)
  end

  test "flags Ecto.UUID.generate() as a schema field default" do
    source = """
    defmodule MyApp.User do
      use Ecto.Schema

      schema "users" do
        field :id, :binary_id, default: Ecto.UUID.generate()
        field :name, :string
      end
    end
    """

    assert ["Ecto field default:"] = triggers(CompileTimeDefault, source)
  end

  test "flags DateTime.utc_now() as an embedded_schema field default" do
    source = """
    defmodule MyApp.Address do
      use Ecto.Schema

      embedded_schema do
        field :created_at, :utc_datetime, default: DateTime.utc_now()
      end
    end
    """

    assert ["Ecto field default:"] = triggers(CompileTimeDefault, source)
  end

  test "does not flag a literal schema field default" do
    source = """
    defmodule MyApp.User do
      use Ecto.Schema

      schema "users" do
        field :active, :boolean, default: true
        field :retries, :integer, default: 0
      end
    end
    """

    assert [] = issues(CompileTimeDefault, source)
  end

  test "flags DateTime.utc_now() as an Ash attribute default" do
    source = """
    defmodule MyApp.Post do
      attributes do
        attribute :created_at, :utc_datetime, default: DateTime.utc_now()
      end
    end
    """

    assert ["Ash attribute default:"] = triggers(CompileTimeDefault, source)
  end

  test "does not flag an Ash attribute default given as a capture" do
    source = """
    defmodule MyApp.Post do
      attributes do
        attribute :created_at, :utc_datetime, default: &DateTime.utc_now/0
      end
    end
    """

    assert [] = issues(CompileTimeDefault, source)
  end

  test "does not flag an Ash attribute default given as an MFA tuple" do
    source = """
    defmodule MyApp.Post do
      attributes do
        attribute :created_at, :utc_datetime, default: {DateTime, :utc_now, []}
      end
    end
    """

    assert [] = issues(CompileTimeDefault, source)
  end

  test "does not flag a field call outside a schema block" do
    source = """
    defmodule MyApp.Form do
      def field(name, opts), do: {name, Ecto.UUID.generate(), opts}
    end
    """

    assert [] = issues(CompileTimeDefault, source)
  end
end
