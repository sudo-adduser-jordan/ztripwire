defmodule ZtripwireWeb.DemoImageFallbackTest do
  use ZtripwireWeb.ConnCase, async: false

  test "demo dashboard uses hooked image fallbacks instead of inline handlers", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")

    assert_no_inline_handlers(html)
    assert_hooked_ids_are_unique(html)

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    assert_no_inline_handlers(html)
    assert_hooked_ids_are_unique(html)
  end

  defp assert_no_inline_handlers(html) do
    refute html =~ "onerror="
    assert html =~ ~s|phx-hook="ImageFallback"|
    assert html =~ ~s|data-img-fallback="/images/alliance-default.png"|
  end

  defp assert_hooked_ids_are_unique(html) do
    tags =
      ~r/<[^>]+phx-hook="ImageFallback"[^>]*>/
      |> Regex.scan(html)
      |> Enum.map(&hd/1)

    assert tags != []

    ids =
      Enum.map(tags, fn tag ->
        assert [_full, id] = Regex.run(~r/\sid="([^"]+)"/, tag)
        id
      end)

    assert length(ids) == length(Enum.uniq(ids))
  end
end
