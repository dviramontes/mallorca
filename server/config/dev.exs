import Config

# Configure your database
config :mallorca_server, MallorcaServer.Repo,
  database: Path.expand("../mallorca_server_dev.db", __DIR__),
  pool_size: 5,
  stacktrace: true,
  show_sensitive_data_on_connection_error: true

# Rebuild browser assets alongside the code reloader.
config :mallorca_server, MallorcaServerWeb.Endpoint,
  # Binding to loopback ipv4 address prevents access from other machines.
  # Change to `ip: {0, 0, 0, 0}` to allow access from other machines.
  http: [ip: {127, 0, 0, 1}],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "wy6p8ojVKuytLcBI7uRBnN4u6qxQLCCg3/7BnirRtSrB68wB08CgoUe7TLnWZ5hy",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:mallorca_server, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:mallorca_server, ~w(--watch)]}
  ]

# For local HTTPS, generate a certificate with `mix phx.gen.cert`.
# Choose a separate HTTPS port. The native relay already uses 4001.

# Enable dev routes for dashboard and mailbox
config :mallorca_server, dev_routes: true

# Do not include metadata nor timestamps in development logs
config :logger, :default_formatter, format: "[$level] $message\n"

# Set a higher stacktrace during development. Avoid configuring such
# in production as building large stacktraces may be expensive.
config :phoenix, :stacktrace_depth, 20

# Initialize plugs at runtime for faster development compilation
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  # Include debug annotations and locations in rendered markup.
  # Changing this configuration will require mix clean and a full recompile.
  debug_heex_annotations: true,
  debug_attributes: true,
  # Enable helpful, but potentially expensive runtime checks
  enable_expensive_runtime_checks: true
