defmodule MallorcaServer.HostListener do
  @moduledoc """
  Transfers each accepted TCP socket to a supervised `HostConn`.
  """
  use GenServer
  require Logger

  alias MallorcaServer.HostConn

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    port = Keyword.get(opts, :port, 4001)
    listen_opts = [:binary, packet: :line, active: false, reuseaddr: true]

    case :gen_tcp.listen(port, listen_opts) do
      {:ok, listen} ->
        Logger.info("HostListener: listening for the host on TCP #{port}")
        # Kick off the (blocking) accept loop without blocking init/1.
        send(self(), :accept)
        {:ok, %{listen: listen, port: port}}

      {:error, reason} ->
        # The web app can still start when the host port is unavailable.
        Logger.error("HostListener: could not listen on #{port}: #{inspect(reason)}")
        :ignore
    end
  end

  @impl true
  def handle_info(:accept, %{listen: listen} = state) do
    {:ok, socket} = :gen_tcp.accept(listen)

    {:ok, pid} =
      DynamicSupervisor.start_child(MallorcaServer.HostConnSupervisor, {HostConn, socket})

    # Activating first could deliver the host’s messages to the listener.
    :ok = :gen_tcp.controlling_process(socket, pid)
    HostConn.activate(pid)

    send(self(), :accept)
    {:noreply, state}
  end
end
