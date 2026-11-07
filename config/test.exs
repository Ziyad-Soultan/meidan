import Config
source = System.fetch_env!("DATABASE_URL") |> URI.parse()
url = System.get_env("TEST_DATABASE_URL") || URI.to_string(%{source | path: "/meidan_test"})

unless String.ends_with?(URI.parse(url).path || "", "_test"),
  do: raise("Tests require a dedicated database ending in _test")

config :meidan, Meidan.Repo, url: url, pool: Ecto.Adapters.SQL.Sandbox, pool_size: 10

config :meidan, MeidanWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: String.duplicate("test-only-not-a-production-secret", 3),
  server: false

config :meidan, owner_token: "test-owner-token", data_dir: "/state/tmp/meidan-exunit"
config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
config :phoenix_live_view, enable_expensive_runtime_checks: true
config :phoenix, sort_verified_routes_query_params: true
