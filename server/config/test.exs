import Config

# Use an isolated SQLite database for the SQL sandbox.
config :mallorca_server, MallorcaServer.Repo,
  database: Path.expand("../mallorca_server_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# LiveView tests use the endpoint without starting an HTTP listener.
config :mallorca_server, MallorcaServerWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "TgHOChjx5lZyKBzIIlu7LthdIpo/XoTkos5DMkciooTe/JWT7F6wBG28zzUQCpRt",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Keep the test listener independent of the development relay.
config :mallorca_server, host_port: 4011

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true
