defmodule ZtripwireWeb.Settings.ThemesComponent do
  use Phoenix.Component
  alias Phoenix.LiveView.JS
  alias Ztripwire.EveImages

  @faction_theme_ids %{
    "amarr" => 500_003,
    "caldari" => 500_001,
    "gallente" => 500_004,
    "minmatar" => 500_002,
    "angel" => 500_011,
    "blood" => 500_012,
    "guristas" => 500_010,
    "sansha" => 500_019,
    "serpentis" => 500_020
  }

  @theme_sections [
    %{
      id: "core",
      label: "Core",
      icon: "hero-cube",
      themes: ["phoenix", "carbon", "eve-online"]
    },
    %{
      id: "faction",
      label: "Faction",
      icon: "hero-flag",
      logos: true,
      themes: ["amarr", "caldari", "gallente", "minmatar"]
    },
    %{
      id: "pirate",
      label: "Pirate",
      icon: "hero-fire",
      logos: true,
      themes: ["angel", "blood", "guristas", "sansha", "serpentis"]
    },
    %{
      id: "common",
      label: "Common",
      icon: "hero-sparkles",
      themes: [
        "nord",
        "dracula",
        "gruvbox",
        "tokyo-night",
        "catppuccin",
        "one-dark",
        "solarized-dark",
        "everforest"
      ]
    }
  ]

  def themes, do: Enum.flat_map(@theme_sections, & &1.themes)

  def theme_sections, do: @theme_sections

  defp theme_icon(theme) do
    @faction_theme_ids
    |> Map.fetch!(theme)
    |> EveImages.faction_logo(64)
  end

  defp custom_background?(url), do: is_binary(url) and url != ""

  attr :settings_tab, :string, default: "account"
  attr :background_image, :string, default: nil
  attr :show_background_image, :boolean, default: true
  attr :show_background_video, :boolean, default: true

  def settings_themes_live(assigns) do
    ~H"""
    <input
      type="radio"
      name="my_tabs_6"
      class="tab"
      aria-label="Theme"
      checked={@settings_tab == "themes"}
      phx-click="settings-tab"
      phx-value-tab="themes"
    />
    <div
      id="theme-settings"
      phx-hook="ThemeSelect"
      class="tab-content w-full max-w-full p-3 sm:p-4"
    >
      <div class="flex min-h-0 w-full max-w-full flex-col gap-3">
        <p class="text-sm font-semibold">Themes</p>
        <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
          <p class="settings-label">Dark mode</p>
          <input
            id="toggle-dark-mode"
            data-mode-toggle
            data-phx-mode="dark"
            type="checkbox"
            title="Switch between light and dark mode"
            class="toggle toggle-primary toggle-sm"
            phx-click={JS.dispatch("phx:set-mode")}
          />
        </div>
        <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
          <p class="settings-label">Solid background</p>
          <input
            id="toggle-solid-background"
            data-solid-toggle
            type="checkbox"
            class="toggle toggle-primary toggle-sm"
            phx-click={JS.dispatch("phx:set-solid")}
          />
        </div>
        <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
          <p class="settings-label">Font</p>
          <select id="font-select" data-font-select class="select select-sm w-full max-w-48">
            <option value="eve">EVE Online</option>
            <option value="sans">Sans</option>
            <option value="mono">Mono</option>
            <option value="serif">Serif</option>
            <option value="theme">Theme default</option>
          </select>
        </div>
        <div class="flex min-w-0 flex-col gap-2">
          <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
            <label for="toggle-background-image" class="settings-label cursor-pointer">
              Background Image
            </label>
            <input
              id="toggle-background-image"
              type="checkbox"
              checked={@show_background_image}
              phx-click="toggle-background-image"
              title="Show or hide the background image"
              class="toggle toggle-primary toggle-sm"
            />
          </div>
          <form
            id="background-image-form"
            phx-change="background-image"
            class="input input-sm ml-0 min-w-0 max-w-full flex-1 sm:ml-44 sm:max-w-64"
          >
            <input
              id="background-image-url"
              type="text"
              name="background"
              value={@background_image || ""}
              placeholder="https://example.com/background.jpg"
              aria-label="Background image URL"
              autocomplete="off"
              class="min-w-0 flex-1 bg-transparent outline-none"
            />
          </form>
        </div>
        <div class="flex min-w-0 flex-col gap-2">
          <div class="flex min-w-0 flex-row flex-wrap items-center gap-2 sm:gap-4">
            <label for="toggle-background-video" class="settings-label cursor-pointer">
              Background Video
            </label>
            <input
              id="toggle-background-video"
              type="checkbox"
              checked={@show_background_video && !custom_background?(@background_image)}
              disabled={custom_background?(@background_image)}
              phx-click="toggle-background-video"
              title={
                if custom_background?(@background_image),
                  do: "A custom background image replaces the EVE background video",
                  else: "Show or hide the EVE background video"
              }
              class="toggle toggle-primary toggle-sm"
            />
          </div>
        </div>
        <%= for section <- theme_sections() do %>
          <div class="flex min-h-0 w-full max-w-full flex-col gap-2">
            <div class="flex items-center gap-1.5">
              <span class={[section.icon, "size-4 opacity-60"]} />
              <p class="settings-section-label">{section.label}</p>
            </div>
            <div
              id={"theme-container-" <> section.id}
              class="flex w-full max-w-full flex-wrap gap-2"
            >
              <%= for theme <- section.themes do %>
                <button
                  id={"theme-button-" <> theme}
                  class="theme-button settings-card border-base-300 hover:border-base-content/40 focus-visible:ring-success w-44 min-w-0 overflow-hidden border transition-colors focus-visible:ring-2 focus-visible:outline-none"
                  phx-click={JS.dispatch("phx:set-theme")}
                  data-phx-theme={theme}
                >
                  <div
                    data-theme={theme}
                    class="text-base-content flex w-full min-w-0 cursor-pointer items-center gap-2 font-sans"
                  >
                    <%= if Map.get(section, :logos, false) do %>
                      <img
                        id={"theme-icon-" <> section.id <> "-" <> theme}
                        src={theme_icon(theme)}
                        alt=""
                        aria-hidden="true"
                        class="size-6 shrink-0 rounded"
                        loading="lazy"
                        phx-hook="ImageFallback"
                        data-img-fallback="/images/alliance-default.png"
                      />
                    <% end %>
                    <div class="min-w-0 flex-1 truncate text-left text-xs font-semibold">{theme}</div>
                    <div class="ml-auto flex shrink-0 items-center gap-1" aria-hidden="true">
                      <span data-theme-swatch class="bg-primary size-2.5" />
                      <span data-theme-swatch class="bg-secondary size-2.5" />
                      <span data-theme-swatch class="bg-accent size-2.5" />
                      <span data-theme-swatch class="bg-neutral size-2.5" />
                    </div>
                  </div>
                </button>
              <% end %>
            </div>
          </div>
        <% end %>
      </div>
    </div>
    """
  end
end
