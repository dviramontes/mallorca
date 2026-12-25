import Config

config :mallorca_server, MallorcaServer.Repo,
  database: Path.expand("../mallorca_server_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

config :mallorca_server, MallorcaServerWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "TgHOChjx5lZyKBzIIlu7LthdIpo/XoTkos5DMkciooTe/JWT7F6wBG28zzUQCpRt",
  server: false

config :logger, level: :warning

config :mallorca_server, host_port: 4011

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  enable_expensive_runtime_checks: true

config :phoenix,
  sort_verified_routes_query_params: true
