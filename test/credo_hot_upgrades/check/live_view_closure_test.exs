defmodule CredoHotUpgrades.Check.LiveViewClosureTest do
  use CredoHotUpgrades.CheckCase

  alias CredoHotUpgrades.Check.LiveViewClosure

  test "flags attach_hook with a local capture, piped" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        {:ok, socket |> attach_hook(:filters, :handle_params, &apply_filters/3)}
      end

      defp apply_filters(_params, _uri, socket), do: {:cont, socket}
    end
    """

    assert ["attach_hook"] = triggers(LiveViewClosure, source)
  end

  test "flags attach_hook with an anonymous function, called with the socket" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        {:ok, attach_hook(socket, :log, :handle_event, fn _event, _params, socket -> {:cont, socket} end)}
      end
    end
    """

    assert ["attach_hook"] = triggers(LiveViewClosure, source)
  end

  test "flags Phoenix.LiveView.attach_hook called by its full name" do
    source = """
    defmodule MyAppWeb.Hooks do
      def on_mount(:default, _params, _session, socket) do
        {:cont, Phoenix.LiveView.attach_hook(socket, :nav, :handle_params, &set_path/3)}
      end

      defp set_path(_params, _uri, socket), do: {:cont, socket}
    end
    """

    assert ["attach_hook"] = triggers(LiveViewClosure, source)
  end

  test "flags attach_hook called through an alias of Phoenix.LiveView" do
    source = """
    defmodule MyAppWeb.Hooks do
      alias Phoenix.LiveView, as: LV

      def on_mount(:default, _params, _session, socket) do
        {:cont, LV.attach_hook(socket, :nav, :handle_params, &set_path/3)}
      end

      defp set_path(_params, _uri, socket), do: {:cont, socket}
    end
    """

    assert ["attach_hook"] = triggers(LiveViewClosure, source)
  end

  test "does not flag attach_hook with a capture through the module" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        socket =
          socket
          |> attach_hook(:filters, :handle_params, &__MODULE__.apply_filters/3)
          |> attach_hook(:nav, :handle_params, &MyAppWeb.Nav.set_path/3)

        {:ok, socket}
      end

      def apply_filters(_params, _uri, socket), do: {:cont, socket}
    end
    """

    assert [] = issues(LiveViewClosure, source)
  end

  test "flags a function assigned by key, piped and with the socket" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        socket = assign(socket, :formatter, fn value -> to_string(value) end)
        {:ok, socket |> assign(:sorter, &sort/1)}
      end

      defp sort(list), do: Enum.sort(list)
    end
    """

    assert ["assign", "assign"] = triggers(LiveViewClosure, source)
  end

  test "flags a function among the pairs of a keyword list or a map" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        socket = assign(socket, title: "Page", on_save: &save/1)
        {:ok, assign(socket, %{on_cancel: fn -> :ok end})}
      end

      defp save(_), do: :ok
    end
    """

    assert ["assign", "assign"] = triggers(LiveViewClosure, source)
  end

  test "does not flag data, a capture through a module, or a function that is only called" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        socket =
          socket
          |> assign(:title, "Page")
          |> assign(:on_save, &__MODULE__.save/1)
          |> assign(count: 1, formatter: {MyApp.Format, :money, []})
          |> assign_new(:user, fn -> nil end)
          |> update(:count, fn count -> count + 1 end)

        {:ok, socket}
      end

      def save(_), do: :ok
    end
    """

    assert [] = issues(LiveViewClosure, source)
  end

  test "does not flag Plug.Conn.assign called by its full name" do
    source = """
    defmodule MyAppWeb.Plug do
      def call(conn, _opts), do: Plug.Conn.assign(conn, :check, fn -> :ok end)
    end
    """

    assert [] = issues(LiveViewClosure, source)
  end

  test "flags a local function as the dom_id of a stream" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        socket =
          socket
          |> stream_configure(:items, dom_id: &dom_id/1)
          |> stream(:rows, [], dom_id: fn row -> "row-" <> row.id end)

        {:ok, socket}
      end

      defp dom_id(item), do: "item-" <> item.id
    end
    """

    assert ["stream dom_id:", "stream_configure dom_id:"] =
             LiveViewClosure |> triggers(source) |> Enum.sort()
  end

  test "does not flag a stream without a local dom_id" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        {:ok, socket |> stream(:rows, []) |> stream_configure(:items, dom_id: &MyAppWeb.Dom.id/1)}
      end
    end
    """

    assert [] = issues(LiveViewClosure, source)
  end

  test "does not flag assign on the assigns of a function component, or on a conn" do
    source = """
    defmodule MyAppWeb.Components do
      def table(assigns) do
        assigns = assign(assigns, :row_id, fn row -> row.id end)
        assigns |> assign(:formatter, &format/1) |> assign(on_click: &click/1)
      end

      def index(conn, _params) do
        conn |> put_status(200) |> assign(:check, fn -> :ok end)
      end

      defp format(value), do: value
      defp click(value), do: value
    end
    """

    assert [] = issues(LiveViewClosure, source)
  end

  test "still flags assign on a socket that is piped through other calls" do
    source = """
    defmodule MyAppWeb.PageLive do
      def mount(_params, _session, socket) do
        {:ok, socket |> assign(:title, "Page") |> assign(:formatter, &format/1)}
      end

      defp format(value), do: value
    end
    """

    assert ["assign"] = triggers(LiveViewClosure, source)
  end
end
