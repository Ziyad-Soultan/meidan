import Config

config :meidan, Meidan.Repo,
  url: System.fetch_env!("DATABASE_URL"),
  stacktrace: true,
  show_sensitive_data_on_connection_error: false,
  pool_size: 10

config :meidan, MeidanWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}],
  check_origin: ["//localhost", "//127.0.0.1"],
  code_reloader: true,
  debug_errors: true,
  secret_key_base: System.fetch_env!("SECRET_KEY_BASE"),
  watchers: []

config :meidan, dev_routes: false
config :logger, :default_formatter, format: "[$level] $message\n"
config :phoenix, :plug_init_mode, :runtime
