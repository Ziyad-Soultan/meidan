import Config
if System.get_env("PHX_SERVER"), do: config(:meidan, MeidanWeb.Endpoint, server: true)

unless config_env() == :test do
  token = System.fetch_env!("MEIDAN_OWNER_TOKEN")
  if byte_size(token) < 32, do: raise("MEIDAN_OWNER_TOKEN must contain at least 32 bytes")

  config :meidan,
    owner_token: token,
    data_dir: System.get_env("MEIDAN_DATA_DIR", Path.expand("~/.local/share/meidan/workspace"))

  config :meidan, Meidan.Repo,
    url: System.fetch_env!("DATABASE_URL"),
    pool_size: String.to_integer(System.get_env("POOL_SIZE", "10"))

  port = String.to_integer(System.get_env("PORT", "4000"))
  ip = if System.get_env("MEIDAN_BIND_ALL") == "1", do: {0, 0, 0, 0}, else: {127, 0, 0, 1}

  config :meidan, MeidanWeb.Endpoint,
    url: [host: System.get_env("PHX_HOST", "localhost"), port: port, scheme: "http"],
    http: [ip: ip, port: port],
    check_origin: ["//localhost", "//127.0.0.1"],
    secret_key_base: System.fetch_env!("SECRET_KEY_BASE")
end
