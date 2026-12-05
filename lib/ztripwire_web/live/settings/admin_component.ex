defmodule ZtripwireWeb.Settings.AdminComponent do
  use Phoenix.Component

  use Phoenix.VerifiedRoutes,
    endpoint: ZtripwireWeb.Endpoint,
    router: ZtripwireWeb.Router,
    statics: ZtripwireWeb.static_paths()

  alias Ztripwire.Accounts

  attr :settings_tab, :string, default: "account"
  attr :character, :any, default: nil
  attr :masks, :list, default: []
  attr :corporations, :list, default: []
  attr :mask_members, :map, default: nil
  attr :mask_corporations, :map, default: nil
  attr :branding, :map, default: nil
  attr :demo?, :boolean, default: false

  def settings_admin_live(assigns) do
    ~H"""
    <ZtripwireWeb.SettingsComponent.settings_tab
      tab="admin"
      label="Admin"
      active={@settings_tab}
      show={admin?(@character)}
    >
      <div class="flex min-h-0 w-full max-w-full flex-col gap-3 overflow-hidden">
        <div class="settings-card w-full max-w-xl border border-base-300">
          <p class="text-sm font-semibold">Branding</p>
          <p class="mt-1 text-xs opacity-60">
            Use a corporation registered to the account as the site logo and name.
          </p>
          <div class="mt-2 flex flex-wrap items-center gap-2">
            <img
              :if={@branding}
              src={@branding.image_url}
              alt={@branding.name}
              class="size-8 rounded"
            />
            <img
              :if={is_nil(@branding)}
              src="/images/logo.svg"
              alt="zTripwire"
              class="h-8 w-auto"
            />
            <span class="text-sm">{if @branding, do: @branding.name, else: "zTripwire"}</span>
          </div>
          <form
            id="branding-form"
            phx-change="set-branding"
            class="mt-2 flex flex-wrap items-center gap-2"
          >
            <select name="corporation_id" class="select select-bordered select-sm w-64">
              <option value="" selected={is_nil(@branding)}>zTripwire default</option>
              <option
                :if={@branding && !Enum.any?(@corporations, &(&1.id == @branding.corporation_id))}
                value={@branding.corporation_id}
                selected
              >
                {@branding.name}
              </option>
              <option
                :for={corporation <- @corporations}
                value={corporation.id}
                selected={@branding && @branding.corporation_id == corporation.id}
              >
                {corporation.name}
              </option>
            </select>
          </form>
          <p :if={@corporations == []} class="mt-1 text-xs opacity-60">
            No corporations yet. Log in with an EVE character to add one.
          </p>
        </div>
        <p class="text-sm font-semibold">Mask administration</p>
        <p class="text-xs opacity-60">
          Manage mask corporations and membership. Create new masks from the Account tab.
        </p>
        <div
          :for={mask <- @masks}
          id={"admin-mask-#{mask.id}"}
          class="settings-card w-full max-w-2xl border border-base-300"
        >
          <div class="flex flex-wrap items-center gap-2">
            <p class="text-sm font-semibold">{mask.name}</p>
            <button
              :if={mask.kind != "personal"}
              type="button"
              class="btn btn-error btn-xs"
              phx-click="delete-mask"
              phx-value-id={mask.id}
              data-confirm="Delete this mask and all of its maps?"
            >
              Delete mask
            </button>
          </div>
          <div :if={mask.kind != "public"} class="mt-2">
            <p class="text-[11px] font-medium uppercase opacity-60">Characters</p>
            <ul class="mt-1 space-y-1">
              <li
                :for={member <- members(@mask_members, @mask_corporations, mask)}
                class="flex items-center gap-2 text-sm"
              >
                <span>{member.name} ({member.eve_id})</span>
                <button
                  type="button"
                  class="btn btn-ghost btn-xs"
                  phx-click="remove-mask-member"
                  phx-value-mask-id={mask.id}
                  phx-value-character-id={member.id}
                  data-confirm="Remove this member?"
                >
                  Remove
                </button>
              </li>
              <li
                :if={members(@mask_members, @mask_corporations, mask) == []}
                class="text-xs opacity-60"
              >
                No characters yet.
              </li>
            </ul>
            <form
              id={"add-mask-member-#{mask.id}"}
              phx-submit="add-mask-member"
              class="mt-2 flex flex-wrap items-center gap-2"
            >
              <input type="hidden" name="mask_id" value={mask.id} />
              <input
                name="eve_id"
                type="number"
                placeholder="EVE ID"
                required
                class="input input-bordered input-sm w-32"
              />
              <input
                name="name"
                type="text"
                placeholder="Character name"
                required
                class="input input-bordered input-sm w-40"
              />
              <button type="submit" class="btn btn-secondary btn-sm">Add member</button>
            </form>
            <p class="mt-2 text-[11px] font-medium uppercase opacity-60">Corporations</p>
            <ul class="mt-1 space-y-1">
              <li
                :for={corporation <- corporations(@mask_corporations, mask)}
                class="flex items-center gap-2 text-sm"
              >
                <span>{corporation.name} ({corporation.corporation_id})</span>
                <button
                  type="button"
                  class="btn btn-ghost btn-xs"
                  phx-click="remove-mask-corporation"
                  phx-value-mask-id={mask.id}
                  phx-value-corporation-id={corporation.corporation_id}
                  data-confirm="Remove this corporation?"
                >
                  Remove
                </button>
              </li>
              <li :if={corporations(@mask_corporations, mask) == []} class="text-xs opacity-60">
                No corporations yet.
              </li>
            </ul>
            <form
              id={"add-mask-corporation-#{mask.id}"}
              phx-submit="add-mask-corporation"
              class="mt-2 flex flex-wrap items-center gap-2"
            >
              <input type="hidden" name="mask_id" value={mask.id} />
              <input
                name="corporation_id"
                type="number"
                placeholder="Corporation ID"
                required
                class="input input-bordered input-sm w-32"
              />
              <input
                name="name"
                type="text"
                placeholder="Corporation name"
                required
                class="input input-bordered input-sm w-40"
              />
              <button type="submit" class="btn btn-secondary btn-sm">Add corporation</button>
            </form>
          </div>
        </div>
        <%= if Application.get_env(:ztripwire, :dev_routes) do %>
          <div class="settings-card w-full max-w-xl border border-base-300">
            <p class="text-sm font-semibold">Developer tools</p>
            <p class="mt-1 text-xs opacity-60">Available in dev builds only.</p>
            <div class="mt-2 flex flex-wrap items-center gap-2">
              <a href={~p"/dev/dashboard"} class="btn btn-secondary btn-sm">Metrics</a>
            </div>
          </div>
        <% end %>
      </div>
    </ZtripwireWeb.SettingsComponent.settings_tab>
    """
  end

  defp admin?(character), do: Accounts.admin?(character)

  defp members(nil, mask_corporations, mask) do
    mask.id
    |> Accounts.list_characters_for_mask()
    |> explicit_members(mask_corporations, mask)
  end

  defp members(mask_members, mask_corporations, mask) do
    mask_members
    |> Map.get(mask.id, [])
    |> explicit_members(mask_corporations, mask)
  end

  defp explicit_members(characters, mask_corporations, %{kind: "corporation"} = mask) do
    corporation_ids =
      List.wrap(mask.eve_owner_id) ++
        Enum.map(corporations(mask_corporations, mask), & &1.corporation_id)

    Enum.reject(characters, &(&1.corporation_id in corporation_ids))
  end

  defp explicit_members(characters, _mask_corporations, %{kind: "alliance", eve_owner_id: owner}) do
    Enum.reject(characters, &(&1.alliance_id == owner))
  end

  defp explicit_members(characters, _mask_corporations, _mask), do: characters

  defp corporations(nil, _mask), do: []
  defp corporations(mask_corporations, mask), do: Map.get(mask_corporations, mask.id, [])
end
