import Config

config :mallorca_server, MallorcaServer.Repo,
  database: Path.expand("../mallorca_server_dev.db", __DIR__),
  pool_size: 5,
  stacktrace: true,
  show_sensitive_data_on_connection_error: true

config :mallorca_server, MallorcaServerWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "wy6p8ojVKuytLcBI7uRBnN4u6qxQLCCg3/7BnirRtSrB68wB08CgoUe7TLnWZ5hy",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:mallorca_server, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:mallorca_server, ~w(--watch)]}
  ]

config :mallorca_server, dev_routes: true

config :logger, :default_formatter, format: "[$level] $message\n"

config :phoenix, :stacktrace_depth, 20

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  debug_heex_annotations: true,
  debug_attributes: true,
  enable_expensive_runtime_checks: true
