defmodule MallorcaServer.DataCase do
  @moduledoc """
  Provides data-layer helpers and rolls back database changes after each test.
  Keep SQLite database tests synchronous.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      alias MallorcaServer.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import MallorcaServer.DataCase
    end
  end

  setup tags do
    MallorcaServer.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  Sets up the sandbox based on the test tags.
  """
  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(MallorcaServer.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
