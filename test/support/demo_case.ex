defmodule ZtripwireWeb.DemoCase do
  use ExUnit.CaseTemplate

  import Phoenix.LiveViewTest

  using do
    quote do
      @endpoint ZtripwireWeb.Endpoint

      use ZtripwireWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import Phoenix.LiveViewTest
      import ZtripwireWeb.DemoCase

      alias Ztripwire.Demo
      alias Ztripwire.Mapping
    end
  end

  setup do
    Ztripwire.ESI.Client.clear()
    Ztripwire.RateLimit.reset()
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  def open_settings(view) do
    view |> element("#settings-button") |> render_click()
  end

  def guide_levels(view) do
    view
    |> element("#map")
    |> render()
    |> then(fn html ->
      ~r/data-guide-y="[-\d.]+"[^>]*>\s*(\d+)\s*<\/span>/
      |> Regex.scan(html, capture: :all_but_first)
      |> List.flatten()
      |> Enum.map(&String.to_integer/1)
    end)
  end
end
