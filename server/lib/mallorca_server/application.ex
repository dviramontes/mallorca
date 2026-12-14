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
      # Room lookup (code -> RoomServer) and the room process supervisor.
      {Registry, keys: :unique, name: MallorcaServer.RoomRegistry},
      {DynamicSupervisor, name: MallorcaServer.RoomSupervisor, strategy: :one_for_one},
      # Start the connection supervisor before the listener accepts hosts.
      {DynamicSupervisor, name: MallorcaServer.HostConnSupervisor, strategy: :one_for_one},
      {MallorcaServer.HostListener,
       port: Application.get_env(:mallorca_server, :host_port, 4001)},
      # Serve requests once the room infrastructure is ready.
      MallorcaServerWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: MallorcaServer.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    MallorcaServerWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
