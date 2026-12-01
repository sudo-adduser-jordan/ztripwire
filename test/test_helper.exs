for name <- ~w(EVESSO_CLIENT_ID EVESSO_CLIENT_SECRET EVESSO_SECRET_KEY) do
  System.delete_env(name)
end

ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Ztripwire.Repo, :manual)
