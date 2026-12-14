defmodule MallorcaServer.RoomServer do
  @moduledoc """
  Maintains one room's host, browser roster and latest grid snapshots.

  Process monitors remove disconnected participants. The host receives
  player changes over TCP. Browser views receive updates through PubSub.
  """
  use GenServer
  require Logger

  alias MallorcaServer.{Rooms, HostConn}

  # Keep names in A–Z operator order.
  @operator_names ~w(add subtract clock delay east if generator halt increment
                     jump konkat lesser multiply north read push query random
                     south track euclid variable west teleport yump lerp)

  def start_link(code) do
    GenServer.start_link(__MODULE__, code, name: Rooms.via(code))
  end

  def attach_host(code, host_pid) do
    GenServer.call(Rooms.via(code), {:attach_host, host_pid})
  end

  def join(code, subscriber_pid) do
    GenServer.call(Rooms.via(code), {:join, subscriber_pid})
  end

  @doc "The room's cached latest snapshots, keyed by player pid (and \"host\")."
  def snapshots(code) do
    GenServer.call(Rooms.via(code), :snapshots)
  catch
    :exit, _ -> %{}
  end

  @doc "Forward a player's edit to the host (fire-and-forget)."
  def edit(code, edit_map) do
    GenServer.cast(Rooms.via(code), {:edit, edit_map})
  end

  @doc "Cache the host snapshot and broadcast it to room subscribers."
  def route_snapshot(code, snapshot) do
    GenServer.cast(Rooms.via(code), {:snapshot, snapshot})
  end

  @doc "A read-only summary of room state for the admin dashboard (nil if gone)."
  def info(code) do
    GenServer.call(Rooms.via(code), :info)
  catch
    :exit, _ -> nil
  end

  @impl true
  def init(code) do
    {:ok, %{code: code, host: nil, players: %{}, snapshots: %{}, bpm: 120, playing: false}}
  end

  @impl true
  def handle_call({:attach_host, host_pid}, _from, state) do
    Process.monitor(host_pid)
    Logger.info("room #{state.code}: host attached")
    state = %{state | host: host_pid}
    broadcast_roster(state)
    {:reply, %{players: roster(state), bpm: state.bpm, playing: state.playing}, state}
  end

  @impl true
  def handle_call({:join, sub}, _from, state) do
    ref = Process.monitor(sub)
    id = gen_player_id()
    name = assign_operator_name(state)
    state = put_in(state.players[sub], %{id: id, name: name, ref: ref})
    Logger.info("room #{state.code}: + #{name} (#{id})")
    notify_host(state, %{t: "player_join", pid: id, name: name})
    broadcast_roster(state)
    {:reply, %{pid: id, name: name}, state}
  end

  def handle_call(:info, _from, state) do
    # Include the native grid in dashboard results only. The host roster lists browsers.
    players =
      if state.host,
        do: roster(state) ++ [%{id: "host", name: "host (native)"}],
        else: roster(state)

    info = %{
      code: state.code,
      host_online: state.host != nil,
      players: players,
      snapshots: state.snapshots
    }

    {:reply, info, state}
  end

  def handle_call(:snapshots, _from, state) do
    {:reply, state.snapshots, state}
  end

  @impl true
  def handle_cast({:edit, edit}, state) do
    notify_host(state, edit)
    {:noreply, state}
  end

  def handle_cast({:snapshot, snapshot}, state) do
    pid = Map.get(snapshot, "pid")

    if pid do
      Phoenix.PubSub.broadcast(
        MallorcaServer.PubSub,
        "room:#{state.code}",
        {:snapshot, snapshot}
      )
    end

    snapshots = if pid, do: Map.put(state.snapshots, pid, snapshot), else: state.snapshots
    {:noreply, %{state | snapshots: snapshots}}
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, pid, _reason}, state) do
    cond do
      pid == state.host ->
        Logger.info("room #{state.code}: host detached")
        state = %{state | host: nil, snapshots: Map.delete(state.snapshots, "host")}
        broadcast_roster(state)
        {:noreply, state}

      Map.has_key?(state.players, pid) ->
        {player, players} = Map.pop(state.players, pid)
        state = %{state | players: players, snapshots: Map.delete(state.snapshots, player.id)}
        Logger.info("room #{state.code}: - #{player.name} (#{player.id})")
        notify_host(state, %{t: "player_leave", pid: player.id})
        broadcast_roster(state)
        {:noreply, state}

      true ->
        {:noreply, state}
    end
  end

  defp roster(state) do
    state.players |> Map.values() |> Enum.map(&%{id: &1.id, name: &1.name})
  end

  # Use numbered names once every operator name is taken.
  defp assign_operator_name(state) do
    used = for {_sub, p} <- state.players, do: p.name

    case Enum.reject(@operator_names, &(&1 in used)) do
      [name | _] ->
        name

      [] ->
        number =
          Stream.iterate(27, &(&1 + 1))
          |> Enum.find(&("operator-#{&1}" not in used))

        "operator-#{number}"
    end
  end

  defp notify_host(%{host: nil}, _msg), do: :ok
  defp notify_host(%{host: host}, msg), do: HostConn.send_msg(host, msg)

  defp broadcast_roster(state) do
    Phoenix.PubSub.broadcast(
      MallorcaServer.PubSub,
      "room:#{state.code}",
      {:roster, roster(state), state.host != nil}
    )
  end

  defp gen_player_id, do: :crypto.strong_rand_bytes(3) |> Base.encode16(case: :lower)
end
