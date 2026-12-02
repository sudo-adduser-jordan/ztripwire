defmodule ZtripwireWeb.Settings.AccountComponent do
  use Phoenix.Component

  import ZtripwireWeb.CharacterVisibilityComponents
  import ZtripwireWeb.FormHelpers, only: [present: 1]
  import ZtripwireWeb.PresenceHelpers, only: [presence_field: 3]
  import ZtripwireWeb.MaskAvatarComponents

  alias Ztripwire.Mapping

  attr :settings_tab, :string, default: "account"
  attr :characters, :list, default: []
  attr :masks, :list, default: []
  attr :corporations, :list, default: []
  attr :new_mask_open, :boolean, default: false
  attr :mask_errors, :list, default: []
  attr :character, :any, default: nil
  attr :mask, :any, default: nil
  attr :sso_configured?, :boolean, default: false
  attr :presences, :map, default: %{}
  attr :current_user, :map, default: nil
  attr :stats, :map, default: nil
  attr :demo?, :boolean, default: false

  def settings_account_live(assigns) do
    assigns =
      assign(assigns, :stats, assigns.stats || Mapping.account_statistics(assigns.character))

    ~H"""
    <input
      type="radio"
      name="my_tabs_6"
      class="tab"
      aria-label="Account"
      checked={@settings_tab == "account"}
      phx-click="settings-tab"
      phx-value-tab="account"
    />
    <div class="tab-content w-full max-w-full p-3 sm:p-4">
      <div class="flex min-h-0 w-full max-w-full flex-col gap-3 overflow-hidden">
        <div class="flex items-center justify-between gap-3">
          <div class="flex min-w-0 flex-wrap items-baseline gap-x-3 gap-y-0.5">
            <p class="text-sm font-semibold">Account</p>
            <p :if={@character && @character.last_login_at} class="truncate text-xs opacity-60">
              Last login: {@character.last_login_at}
            </p>
          </div>
          <form :if={@current_user} action="/auth/logout" method="post" class="shrink-0">
            <input type="hidden" name="_method" value="delete" />
            <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
            <button
              type="submit"
              class="btn btn-ghost btn-xs"
              title={"Log out #{@current_user.name}"}
            >
              Logout
            </button>
          </form>
        </div>

        <div class="flex items-center justify-between gap-2">
          <p class="text-xs font-medium opacity-70">Characters</p>
          <div class="flex items-center gap-2">
            <a
              :if={@sso_configured?}
              href="/auth/evesso"
              title="Add character via EVE SSO"
              class="btn btn-ghost btn-xs"
            >
              Add
            </a>
            <button
              :if={!@sso_configured?}
              type="button"
              class="btn btn-ghost btn-xs"
              title="EVE SSO is not configured"
              phx-click="add-character"
            >
              Add
            </button>
            <span class="badge badge-ghost badge-xs tabular-nums">{length(@characters)}</span>
          </div>
        </div>
        <div
          id="character-cards"
          phx-hook="CardGrid"
          data-card-grid
          class="grid w-full max-w-full grid-cols-2 gap-2 md:grid-cols-3 2xl:grid-cols-4"
        >
          <div
            :for={entry <- @characters}
            id={"character-card-#{entry.id}"}
            role="button"
            tabindex={if current_character?(@character, entry), do: "0", else: "-1"}
            aria-label={tracking_title(entry)}
            aria-pressed={to_string(tracked?(entry))}
            aria-current={current_character?(@character, entry) && "true"}
            data-card
            class={[
              "settings-card relative flex min-w-0 items-center gap-2 border transition-colors hover:border-base-content/40 focus-visible:ring-2 focus-visible:ring-success focus-visible:outline-none",
              tracked?(entry) && "border-success ring-1 ring-success",
              !tracked?(entry) && "border-base-300"
            ]}
          >
            <button
              type="button"
              phx-click="toggle-character-tracked"
              phx-value-id={entry.id}
              tabindex="-1"
              data-card-action
              title={tracking_title(entry)}
              aria-label={tracking_title(entry)}
              class="absolute inset-0 z-0 hover:cursor-pointer"
            ></button>
            <div class="pointer-events-none relative z-10 flex min-w-0 flex-1 items-center gap-2">
              <.character_ship_toggle
                id={"account-ship-#{entry.id}"}
                character={entry}
                ship_type_id={presence_field(@presences, entry, :ship_type_id)}
              />
              <.character_portrait_toggle id={"account-portrait-#{entry.id}"} character={entry} />
              <div class="min-w-0 flex-1">
                <div class="truncate text-xs font-semibold">{entry.name}</div>
                <div class="truncate text-[11px] opacity-70">{corporation(entry)}</div>
                <div class="truncate text-[11px] opacity-70">
                  {presence_line(@presences, entry)}
                </div>
                <div class="mt-0.5 flex min-w-0 flex-row flex-wrap gap-1">
                  <div class={[
                    "badge badge-xs",
                    if(presence_field(@presences, entry, :online) == true,
                      do: "badge-success",
                      else: "badge-ghost"
                    )
                  ]}>
                    {if presence_field(@presences, entry, :online) == true,
                      do: "Online",
                      else: "Offline"}
                  </div>
                </div>
              </div>
              <button
                type="button"
                class="btn btn-ghost btn-xs pointer-events-auto shrink-0 p-1"
                title={"Remove #{entry.name}"}
                data-confirm={"Remove #{entry.name}?"}
                phx-click="remove-character"
                phx-value-id={entry.id}
              >
                Remove
              </button>
            </div>
          </div>
          <div
            :if={@characters == []}
            class="settings-empty col-span-full"
          >
            No characters yet. Log in with EVE SSO to add one.
          </div>
        </div>

        <div class="flex items-center justify-between gap-2">
          <p class="text-xs font-medium opacity-70">Masks</p>
          <div class="flex items-center gap-2">
            <button
              :if={admin?(@character)}
              type="button"
              class="btn btn-ghost btn-xs"
              title="New mask"
              phx-click="toggle-new-mask"
            >
              Add
            </button>
            <span class="badge badge-ghost badge-xs tabular-nums">{length(@masks)}</span>
          </div>
        </div>
        <form
          :if={admin?(@character) and @new_mask_open}
          id="new-mask-form"
          phx-submit="create-mask"
          class="settings-card flex flex-col gap-2 border border-base-300"
        >
          <p class="text-sm font-semibold">New mask</p>
          <div class="flex flex-wrap items-center gap-2">
            <input
              name="name"
              type="text"
              placeholder="Mask name"
              required
              class="input input-bordered input-sm w-48"
            />
            <select name="corporation_id" class="select select-bordered select-sm w-56">
              <option value="">Members only</option>
              <option :for={corporation <- @corporations} value={corporation.id}>
                {corporation.name}
              </option>
            </select>
            <button type="submit" class="btn btn-primary btn-sm">Create</button>
            <button type="button" class="btn btn-ghost btn-sm" phx-click="cancel-new-mask">
              Cancel
            </button>
          </div>
          <p :if={@mask_errors != []} class="text-xs text-error">
            {Enum.join(@mask_errors, ", ")}
          </p>
        </form>
        <div
          id="mask-cards"
          phx-hook="CardGrid"
          data-card-grid
          class="grid w-full max-w-full grid-cols-2 gap-2 md:grid-cols-3 2xl:grid-cols-4"
        >
          <div
            :for={entry <- @masks}
            id={"mask-card-#{entry.id}"}
            role="button"
            tabindex={if current_mask?(@mask, entry), do: "0", else: "-1"}
            aria-label={"Switch to #{entry.name}"}
            aria-current={current_mask?(@mask, entry) && "true"}
            data-card
            class={[
              "settings-card relative flex min-w-0 items-center gap-2 border transition-colors hover:border-base-content/40 focus-visible:ring-2 focus-visible:ring-success focus-visible:outline-none",
              current_mask?(@mask, entry) && "border-success ring-1 ring-success",
              !current_mask?(@mask, entry) && "border-base-300"
            ]}
          >
            <button
              type="button"
              phx-click="switch-mask"
              phx-value-id={entry.id}
              tabindex="-1"
              data-card-action
              title={"Switch to #{entry.name}"}
              aria-label={"Switch to #{entry.name}"}
              class="absolute inset-0 z-0 hover:cursor-pointer"
            ></button>
            <div class="pointer-events-none relative z-10 flex min-w-0 flex-1 items-center gap-2">
              <.mask_avatar
                id={"account-mask-avatar-#{entry.id}"}
                mask={entry}
                dot={(current_mask?(@mask, entry) && "avatar-online") || "avatar-offline"}
                demo?={@demo?}
              />
              <div class="min-w-0 flex-1">
                <div class="truncate text-xs font-semibold">{entry.name}</div>
                <div class="truncate text-[11px] opacity-70 capitalize">{entry.kind || "custom"}</div>
                <div class="mt-0.5 flex min-w-0 flex-row flex-wrap gap-1">
                  <div class={["badge badge-xs", mask_badge(entry.kind)]}>
                    {entry.kind || "custom"}
                  </div>
                </div>
              </div>
              <button
                :if={admin?(@character) and entry.kind != "personal"}
                type="button"
                class="btn btn-ghost btn-xs pointer-events-auto shrink-0 p-1"
                title={"Remove #{entry.name}"}
                data-confirm={"Delete #{entry.name} and all of its maps?"}
                phx-click="delete-mask"
                phx-value-id={entry.id}
              >
                Remove
              </button>
            </div>
          </div>
          <div
            :if={@masks == []}
            class="settings-empty col-span-full"
          >
            No masks yet. Masks are shared across characters.
          </div>
        </div>

        <p class="text-xs font-medium opacity-70">Statistics</p>
        <p :if={is_nil(@character)} class="text-xs opacity-60">
          Log in with EVE SSO to track personal statistics.
        </p>
        <div class="flex w-full max-w-full flex-wrap gap-3">
          <div class="settings-card w-44 max-w-full border border-base-300">
            <p class="text-xs font-semibold">Signatures</p>
            <dl class="mt-2 space-y-1 text-xs tabular-nums">
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Added</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.signatures_added)}</dd>
              </div>
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Updated</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.signatures_updated)}</dd>
              </div>
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Deleted</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.signatures_deleted)}</dd>
              </div>
            </dl>
          </div>
          <div class="settings-card w-44 max-w-full border border-base-300">
            <p class="text-xs font-semibold">Wormholes</p>
            <dl class="mt-2 space-y-1 text-xs tabular-nums">
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Added</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.wormholes_added)}</dd>
              </div>
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Updated</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.wormholes_updated)}</dd>
              </div>
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Deleted</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.wormholes_deleted)}</dd>
              </div>
            </dl>
          </div>
          <div class="settings-card w-44 max-w-full border border-base-300">
            <p class="text-xs font-semibold">Comments</p>
            <dl class="mt-2 space-y-1 text-xs tabular-nums">
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Added</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.comments_added)}</dd>
              </div>
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Updated</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.comments_updated)}</dd>
              </div>
              <div class="flex items-baseline justify-between gap-2">
                <dt class="whitespace-nowrap opacity-70">Deleted</dt>
                <dd class="whitespace-nowrap">{format_count(@stats.comments_deleted)}</dd>
              </div>
            </dl>
          </div>
        </div>
        <div class="settings-card w-fit max-w-full border border-base-300">
          <p class="text-xs font-semibold">Activity</p>
          <dl class="mt-2 space-y-1 text-xs tabular-nums">
            <div class="flex items-baseline justify-between gap-6">
              <dt class="whitespace-nowrap opacity-70">Systems visited</dt>
              <dd class="whitespace-nowrap">{format_count(@stats.systems_visited)}</dd>
            </div>
            <div class="flex items-baseline justify-between gap-6">
              <dt class="whitespace-nowrap opacity-70">Logins</dt>
              <dd class="whitespace-nowrap">{format_count(@stats.logins)}</dd>
            </div>
            <div class="flex items-baseline justify-between gap-6">
              <dt class="whitespace-nowrap opacity-70">Last login</dt>
              <dd class="whitespace-nowrap">{format_login(@stats.last_login)}</dd>
            </div>
          </dl>
        </div>
      </div>
    </div>
    """
  end

  defp current_character?(%{id: id}, %{id: other_id}), do: id == other_id
  defp current_character?(_, _), do: false

  defp tracked?(%{tracked: false}), do: false
  defp tracked?(_character), do: true

  defp tracking_title(%{name: name, tracked: false}), do: "Track #{name} on map"
  defp tracking_title(%{name: name}), do: "Stop tracking #{name} on map"

  defp admin?(character), do: Ztripwire.Accounts.admin?(character)

  defp current_mask?(%{id: id}, %{id: other_id}), do: id == other_id
  defp current_mask?(_, _), do: false

  defp presence_line(presences, character) do
    ship = ship_label(presences, character)
    system = present(presence_field(presences, character, :system_name))

    case {ship, system} do
      {nil, nil} -> "Location unknown"
      {nil, system} -> system
      {ship, nil} -> ship
      {ship, system} -> "#{ship} · #{system}"
    end
  end

  defp ship_label(presences, character) do
    present(presence_field(presences, character, :ship_type_name)) ||
      custom_ship_name(presence_field(presences, character, :ship_name))
  end

  defp custom_ship_name(name) do
    case present(name) do
      "/" -> nil
      other -> other
    end
  end

  defp corporation(%{corporation_name: name}) when is_binary(name) and name != "",
    do: name

  defp corporation(%{corporation_id: id}) when is_integer(id),
    do: "Corp #{id}"

  defp corporation(_), do: "Unknown corporation"

  defp mask_badge("personal"), do: "badge-info"
  defp mask_badge("public"), do: "badge-warning"
  defp mask_badge("demo"), do: "badge-warning"
  defp mask_badge("corporation"), do: "badge-success"
  defp mask_badge("alliance"), do: "badge-accent"
  defp mask_badge(_), do: "badge-neutral"

  defp format_count(n) when is_integer(n) and n >= 0 do
    n
    |> Integer.to_string()
    |> String.graphemes()
    |> Enum.reverse()
    |> Enum.chunk_every(3)
    |> Enum.map(&Enum.reverse/1)
    |> Enum.reverse()
    |> Enum.map_join(",", &Enum.join/1)
  end

  defp format_count(_), do: "0"

  defp format_login(%DateTime{} = login) do
    Calendar.strftime(login, "%Y-%m-%d %H:%M:%S")
  end

  defp format_login(%NaiveDateTime{} = login) do
    Calendar.strftime(login, "%Y-%m-%d %H:%M:%S")
  end

  defp format_login(_), do: "—"
end
