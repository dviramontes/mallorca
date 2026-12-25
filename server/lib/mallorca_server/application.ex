defmodule MallorcaServer.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      MallorcaServerWeb.Telemetry,
      MallorcaServer.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:mallorca_server, :ecto_repos), skip: skip_migrations?()},
      {DNSCluster, query: Application.get_env(:mallorca_server, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: MallorcaServer.PubSub},
      {Registry, keys: :unique, name: MallorcaServer.RoomRegistry},
      {DynamicSupervisor, name: MallorcaServer.RoomSupervisor, strategy: :one_for_one},
      {DynamicSupervisor, name: MallorcaServer.HostConnSupervisor, strategy: :one_for_one},
      {MallorcaServer.HostListener,
       port: Application.get_env(:mallorca_server, :host_port, 4001)},
      MallorcaServerWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: MallorcaServer.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    MallorcaServerWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    System.get_env("RELEASE_NAME") == nil
  end
end
