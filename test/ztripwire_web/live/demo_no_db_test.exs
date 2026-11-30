defmodule ZtripwireWeb.DemoNoDbTest do
  use ZtripwireWeb.ConnCase, async: false

  setup do
    handler = {__MODULE__, self()}
    parent = self()

    :telemetry.attach(
      handler,
      [:ztripwire, :repo, :query],
      fn _event, _measurements, metadata, _config ->
        send(parent, {:repo_query, metadata[:source], metadata[:query]})
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach(handler) end)
    :ok
  end

  test "anonymous demo never queries the repo", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")

    assert html =~ "Nova Kess"
    assert html =~ "Iris Vale"
    assert html =~ "Demo User"
    assert html =~ "24317"
    assert html =~ "Demo Corporation"
    assert html =~ "/images/alliance-default.png"

    view |> element("#settings-button") |> render_click()
    view |> element("#toggle-row-guides") |> render_click()
    view |> element("#reset-map-settings") |> render_click()
    view |> element("#lock-button") |> render_click()

    render_click(view, "toggle-collapse", %{"id" => "10"})
    render_click(view, "expand-all", %{})

    render_click(view, "global-paste", %{
      "text" => "NEW-001\tCosmic Signature\tUnstable Wormhole (K162)\t100.00%\t1.00 AU"
    })

    view |> element("#note-compose-toggle") |> render_click()

    view
    |> element("form[phx-submit='comment-submit']")
    |> render_submit(%{"comment" => "demo note"})

    render_click(view, "toggle-favorite", %{})
    view |> element("#show-favorite") |> render_click()
    view |> element("#show-favorite") |> render_click()

    view
    |> element("#chain-map text[phx-click='open-node-signature']", "ABC-123")
    |> render_click()

    assert render(view) =~ "sig-modal"

    view
    |> element("#sig-modal button[aria-label='Close']")
    |> render_click()

    view
    |> element("#signatures button.font-mono[title='Edit signature']", "ABC-123")
    |> render_click()

    assert render(view) =~ "Edit Signature"

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{
        "sig_id" => "ABC-123",
        "kind" => "signature",
        "site_type" => "wormhole",
        "type_name" => "Unstable Wormhole (O477)",
        "type_id" => "30744",
        "life_length" => "259200",
        "scanned_at" => "2026-01-01T08:00",
        "bookmark" => "Demo"
      }
    })

    refute render(view) =~ "sig-modal"

    view |> element("#newTab") |> render_click()
    view |> element("#map-edit") |> render_click()
    view |> element("#map-modal #delete-map") |> render_click()

    view |> element("#toggle-automapper") |> render_click()
    render_click(view, "toggle-character-tracked", %{"id" => "1"})
    render_click(view, "toggle-ship-visibility", %{"id" => "1"})

    view |> element("#map-edit") |> render_click()
    render_submit(view, "save-map-settings", %{"map" => %{"name" => "Demo", "home" => "Home"}})

    view
    |> element("#system-search-form")
    |> render_submit(%{"search" => "Jita"})

    view |> element("#system-feed-toggle") |> render_click()
    assert render(view) =~ "Recent kills"
    view |> element("#system-feed-toggle") |> render_click()
    render_click(view, "chart-range", %{"range" => "week"})
    view |> element("#system-open-window") |> render_click()
    assert render(view) =~ "Opened in the EVE client (demo)"
    view |> element("#system-set-destination") |> render_click()
    assert render(view) =~ "Autopilot destination set (demo)"

    render_click(view, "add-character", %{})
    assert render(view) =~ "Rook Mercer"

    render_click(view, "toggle-character-tracked", %{"id" => "4"})
    render_click(view, "remove-character", %{"id" => "4"})

    render_click(view, "set-branding", %{"corporation_id" => "98500001"})
    assert render(view) =~ "Branding set to Demo Corporation (demo)"
    render_click(view, "set-branding", %{"corporation_id" => ""})

    view |> element("#map-edit") |> render_click()
    view |> element("#refresh-thera") |> render_click()

    render_submit(view, "save-map-settings", %{
      "map" => %{"name" => "Demo", "home" => "Home", "include_thera" => "false"}
    })

    render_click(view, "apply-layout", %{"id" => "core:compact"})
    render_click(view, "reset-layout", %{})
    render_click(view, "delete-layout", %{"id" => "core:compact"})

    render_click(view, "settings-tab", %{"tab" => "account"})
    render_click(view, "settings-tab", %{"tab" => "admin"})

    render_click(view, "switch-mask", %{"id" => "3"})
    render_click(view, "switch-mask", %{"id" => "4"})
    render_click(view, "switch-mask", %{"id" => "2"})

    render_click(view, "create-mask", %{"name" => "In Memory", "corporation_id" => ""})

    render_click(view, "add-mask-corporation", %{
      "mask_id" => "3",
      "corporation_id" => "98500299",
      "name" => "Test Corp"
    })

    render_click(view, "remove-mask-corporation", %{
      "mask_id" => "3",
      "corporation_id" => "98500299"
    })

    render_click(view, "add-mask-member", %{
      "mask_id" => "3",
      "eve_id" => "555002",
      "name" => "Sneaky"
    })

    render_click(view, "remove-mask-member", %{
      "mask_id" => "3",
      "character_id" => "555002"
    })

    render_click(view, "delete-mask", %{"id" => "3"})

    queries = collect_queries([])
    assert queries == []
  end

  defp collect_queries(acc) do
    receive do
      {:repo_query, source, query} -> collect_queries([{source, query} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end
end
