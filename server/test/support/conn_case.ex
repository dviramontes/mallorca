defmodule MallorcaServerWeb.ConnCase do
  @moduledoc """
  Builds a connection for Phoenix tests and imports `Phoenix.ConnTest`.
  Database isolation uses `MallorcaServer.DataCase`.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint MallorcaServerWeb.Endpoint

      use MallorcaServerWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import MallorcaServerWeb.ConnCase
    end
  end

  setup tags do
    MallorcaServer.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
