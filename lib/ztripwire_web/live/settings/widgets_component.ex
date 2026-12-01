defmodule ZtripwireWeb.Settings.WidgetsComponent do
  use Phoenix.Component

  attr :settings_tab, :string, default: "account"
  attr :widget_system, :boolean, default: true
  attr :widget_notes, :boolean, default: true
  attr :widget_signatures, :boolean, default: true
  attr :widget_map, :boolean, default: true

  def settings_widgets_live(assigns) do
    ~H"""
    <input
      type="radio"
      name="my_tabs_6"
      class="tab"
      aria-label="Widgets"
      checked={@settings_tab == "widgets"}
      phx-click="settings-tab"
      phx-value-tab="widgets"
    />
    <div class="tab-content w-full max-w-full p-3 sm:p-4">
      <div class="flex min-h-0 w-full max-w-full flex-col gap-3 overflow-hidden">
        <p class="text-sm font-semibold">Widgets</p>
        <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
          <label for="toggle-widget-system" class="settings-label cursor-pointer">System</label>
          <input
            id="toggle-widget-system"
            type="checkbox"
            checked={@widget_system}
            phx-click="toggle-widget"
            phx-value-widget="system"
            class="toggle toggle-primary toggle-sm"
          />
        </div>

        <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
          <label for="toggle-widget-notes" class="settings-label cursor-pointer">Notes</label>
          <input
            id="toggle-widget-notes"
            type="checkbox"
            checked={@widget_notes}
            phx-click="toggle-widget"
            phx-value-widget="notes"
            class="toggle toggle-primary toggle-sm"
          />
        </div>

        <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
          <label for="toggle-widget-signatures" class="settings-label cursor-pointer">Signatures</label>
          <input
            id="toggle-widget-signatures"
            type="checkbox"
            checked={@widget_signatures}
            phx-click="toggle-widget"
            phx-value-widget="signatures"
            class="toggle toggle-primary toggle-sm"
          />
        </div>

        <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
          <label for="toggle-widget-map" class="settings-label cursor-pointer">Map</label>
          <input
            id="toggle-widget-map"
            type="checkbox"
            checked={@widget_map}
            phx-click="toggle-widget"
            phx-value-widget="map"
            class="toggle toggle-primary toggle-sm"
          />
        </div>
      </div>
    </div>
    """
  end
end
