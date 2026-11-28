defmodule ZtripwireWeb.LiveComponents.Settings.AdminLive do
  use Phoenix.Component

  alias Ztripwire.Accounts

  attr :settings_tab, :string, default: "account"
  attr :character, :any, default: nil
  attr :masks, :list, default: []
  attr :corporations, :list, default: []
  attr :mask_members, :map, default: nil

  def settings_admin_live(assigns) do
    ~H"""
    <input
      :if={admin?(@character)}
      type="radio"
      name="my_tabs_6"
      class="tab"
      aria-label="Admin"
      checked={@settings_tab == "admin"}
      phx-click="settings-tab"
      phx-value-tab="admin"
    />
    <div :if={admin?(@character)} class="tab-content w-full max-w-full overflow-hidden p-3 sm:p-4">
      <div class="flex min-h-0 w-full max-w-full flex-col gap-3 overflow-hidden">
        <p class="text-sm font-semibold">Mask administration</p>
        <p class="text-xs opacity-60">
          Manage mask corporations and membership. Create new masks from the Account tab. Demo admins are scoped to demo masks only.
        </p>
        <div :for={mask <- @masks} class="settings-card border border-base-300">
          <div class="flex flex-wrap items-center gap-2">
            <p class="text-sm font-semibold">{mask.name} ({mask.kind})</p>
            <button
              :if={mask.kind != "personal"}
              type="button"
              class="btn btn-error btn-xs ml-auto"
              phx-click="delete-mask"
              phx-value-id={mask.id}
              data-confirm="Delete this mask and all of its maps?"
            >
              Delete mask
            </button>
          </div>
          <ul class="mt-1 space-y-1">
            <li
              :for={member <- members(@mask_members, mask)}
              class="flex items-center gap-2 text-sm"
            >
              <span>{member.name} ({member.eve_id})</span>
              <span :if={member.is_admin} class="badge badge-warning badge-xs">admin</span>
              <button
                type="button"
                class="btn btn-ghost btn-xs ml-auto"
                phx-click="remove-mask-member"
                phx-value-mask-id={mask.id}
                phx-value-character-id={member.id}
                data-confirm="Remove this member?"
              >
                Remove
              </button>
            </li>
          </ul>
          <form
            :if={mask.kind != "personal"}
            id={"attach-corp-form-#{mask.id}"}
            phx-submit="attach-mask-corporation"
            class="mt-2 flex flex-wrap items-center gap-2"
          >
            <input type="hidden" name="mask_id" value={mask.id} />
            <select name="corporation_id" class="select select-bordered select-xs w-48">
              <option value="" selected={is_nil(mask.eve_owner_id)}>Members only</option>
              <option
                :if={mask.eve_owner_id && not Enum.any?(@corporations, &(&1.id == mask.eve_owner_id))}
                value={mask.eve_owner_id}
                selected
              >
                Corporation {mask.eve_owner_id}
              </option>
              <option
                :for={corporation <- @corporations}
                value={corporation.id}
                selected={mask.eve_owner_id == corporation.id}
              >
                {corporation.name}
              </option>
            </select>
            <button type="submit" class="btn btn-secondary btn-xs">Apply corporation</button>
          </form>
          <form phx-submit="add-mask-member" class="mt-2 flex flex-wrap items-center gap-2">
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
        </div>
        <%= if Application.get_env(:ztripwire, :dev_routes) do %>
          <div class="settings-card border border-base-300">
            <p class="text-sm font-semibold">Developer tools</p>
            <p class="mt-1 text-xs opacity-60">Available in dev builds only.</p>
            <div class="mt-2 flex flex-wrap items-center gap-2">
              <a href="/dev/dashboard" class="btn btn-secondary btn-sm">Metrics</a>
            </div>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  defp admin?(%{is_admin: true}), do: true
  defp admin?(_), do: false

  defp members(nil, mask), do: Accounts.list_characters_for_mask(mask.id)
  defp members(mask_members, mask), do: Map.get(mask_members, mask.id, [])
end
