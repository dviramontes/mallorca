defmodule MallorcaServerWeb.ConnCase do
  @moduledoc """
  Builds a connection for Phoenix tests and imports `Phoenix.ConnTest`.
  Database isolation uses `MallorcaServer.DataCase`.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint MallorcaServerWeb.Endpoint

      use MallorcaServerWeb, :verified_routes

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
