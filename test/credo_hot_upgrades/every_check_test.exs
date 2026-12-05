defmodule CredoHotUpgrades.EveryCheckTest do
  use CredoHotUpgrades.CheckCase

  {config, _bindings} = Code.eval_file("priv/default.credo.exs")
  @checks config.configs |> hd() |> Map.fetch!(:checks) |> Enum.map(&elem(&1, 0))

  # `__MODULE__.Sub` is an alias whose first part is not an atom. It is written in a
  # call, a type, an attribute, a child spec and a capture, so every check meets it.
  test "no check crashes on a module named through __MODULE__" do
    source = """
    defmodule MyApp.Terminal do
      use Application
      use GenServer
      use Supervisor

      @type t :: __MODULE__.Options.t()
      @default __MODULE__.Options.default()
      @behaviour __MODULE__.Behaviour

      def start(_type, _args) do
        __MODULE__.Instrumentation.setup()
        :ok = __MODULE__.Flags.load()
        Supervisor.start_link([{__MODULE__.Worker, []}, {__MODULE__.Task, fn -> :ok end}], strategy: :one_for_one)
      end

      def init(attrs) do
        __MODULE__.Registry.put(:started, true)
        :ets.insert(:terminals, {:options, __MODULE__.Options.build(attrs)})
        :telemetry.attach("id", [:event], &__MODULE__.Handler.handle/4, nil)
        :logger.add_primary_filter(:mine, {&__MODULE__.Filter.filter/2, []})
        {:ok, %{handler: &__MODULE__.Handler.handle/4, state: __MODULE__.State.new(attrs)}}
      end

      def mount(_params, _session, socket) do
        socket = __MODULE__.Hooks.attach_hook(socket, :nav, :handle_params, &__MODULE__.Hooks.nav/3)
        {:ok, __MODULE__.Assigns.assign(socket, :formatter, &__MODULE__.Format.money/1)}
      end

      def loop(socket) do
        {:ok, client} = :gen_tcp.accept(socket)
        __MODULE__.Handler.start(client)

        receive do
          :stop -> __MODULE__.Handler.stop(client)
        after
          0 -> __MODULE__.loop(socket)
        end
      end
    end
    """

    for check <- @checks do
      assert is_list(issues(check, source)), "#{inspect(check)} did not return its issues"
    end
  end
end
