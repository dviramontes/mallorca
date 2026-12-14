# Project defaults load before dependencies.
import Config

config :mallorca_server,
  ecto_repos: [MallorcaServer.Repo],
  generators: [timestamp_type: :utc_datetime]

# Override the dashboard credentials in runtime.exs for production.
config :mallorca_server, :admin_auth, username: "admin", password: "mallorca"

# Configure the endpoint
config :mallorca_server, MallorcaServerWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: MallorcaServerWeb.ErrorHTML, json: MallorcaServerWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: MallorcaServer.PubSub,
  live_view: [signing_salt: "GrKPGbsP"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  mallorca_server: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.0",
  mallorca_server: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Load environment overrides last.
import_config "#{config_env()}.exs"
