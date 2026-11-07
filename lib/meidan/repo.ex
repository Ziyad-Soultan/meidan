defmodule Meidan.Repo do
  use Ecto.Repo,
    otp_app: :meidan,
    adapter: Ecto.Adapters.Postgres
end
