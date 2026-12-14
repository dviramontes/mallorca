import Config

# The asset deployment task generates this manifest.
config :mallorca_server, MallorcaServerWeb.Endpoint,
  cache_static_manifest: "priv/static/cache_manifest.json"

# Phoenix reads force_ssl at compile time. It also enables HSTS.
config :mallorca_server, MallorcaServerWeb.Endpoint,
  force_ssl: [
    rewrite_on: [:x_forwarded_proto],
    exclude: [
      # paths: ["/health"],
      hosts: ["localhost", "127.0.0.1"]
    ]
  ]

# Do not print debug messages in production
config :logger, level: :info

# Runtime production configuration, including reading
# of environment variables, is done on config/runtime.exs.
