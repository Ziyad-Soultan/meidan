defmodule MeidanWeb.PageController do
  use MeidanWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
