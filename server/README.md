# Mallorca server

The Phoenix app serves the browser editor and admin dashboard.
For a full session, follow the [host and browser quickstart](../README.md#browser-players).

## Run the server independently

From `server/`, install dependencies and start Phoenix.

```sh
mix setup
mix phx.server
```

Open [localhost:4000](http://localhost:4000). The development endpoint
binds to loopback. Both `/` and the legacy `/room/:code` URL open `MYROOM`.

The native host connects over TCP on port 4001. See the
[relay protocol](../docs/m6-network-protocol.md) for message formats.

## Development

Run `mix precommit` before submitting changes. The test listener uses port
4011 so the development server can keep running.

Import local browser dependencies from `assets/vendor` by relative path.
For npm packages, run `npm install <package> --prefix assets` and import
by package name. If esbuild emits a separate stylesheet, link it from
`root.html.heex`.

## Releases

Run `mix assets.deploy` before starting production to generate the static
asset manifest. Start the release with `PHX_SERVER=true bin/mallorca_server start`.
The `bin/server` script from `mix phx.gen.release` sets this variable for you.
