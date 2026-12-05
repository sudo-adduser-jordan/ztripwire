defmodule ZtripwireWeb.CharacterVisibilityComponents do
  use Phoenix.Component

  import ZtripwireWeb.IconComponent

  alias Ztripwire.EveImages

  attr :id, :string, required: true
  attr :character, :map, required: true
  attr :ship_type_id, :any, default: nil
  attr :size, :string, default: "sm", values: ["sm", "lg"]

  def character_ship_toggle(assigns) do
    assigns =
      assign(assigns,
        ship_img: ship_render(assigns[:ship_type_id]),
        hidden?: !assigns.character.ship_on_chain,
        button_class: ship_button_class(assigns.size),
        image_class: ship_image_class(assigns.size)
      )

    ~H"""
    <button
      type="button"
      phx-click="toggle-ship-visibility"
      phx-value-id={@character.id}
      title={ship_title(@character)}
      class={@button_class}
    >
      <img
        :if={@ship_img}
        id={@id}
        src={@ship_img}
        alt=""
        loading="lazy"
        class={[@image_class, @hidden? && "opacity-40"]}
        phx-hook="ImageFallback"
        data-img-fallback={ship_fallback(@ship_type_id)}
        data-img-fallback-mode="hide"
      />
      <.icon
        name="hero-cube"
        class={[@image_class, @hidden? && "opacity-40", @ship_img && "hidden"]}
      />
    </button>
    """
  end

  attr :id, :string, required: true
  attr :character, :map, required: true
  attr :size, :string, default: "sm", values: ["sm", "lg"]

  def character_portrait_toggle(assigns) do
    assigns =
      assign(assigns,
        tracked?: Map.get(assigns.character, :tracked, true) != false,
        hidden?: !assigns.character.character_on_chain,
        avatar_class: avatar_class(assigns.size)
      )

    ~H"""
    <button
      type="button"
      phx-click="toggle-character-visibility"
      phx-value-id={@character.id}
      title={character_title(@character)}
      class="pointer-events-auto shrink-0 hover:cursor-pointer"
    >
      <div class={["avatar", if(@tracked?, do: "avatar-online", else: "avatar-offline")]}>
        <div class={@avatar_class}>
          <img
            id={@id}
            src={portrait(@character)}
            alt=""
            loading="lazy"
            class={@hidden? && "opacity-40"}
            phx-hook="ImageFallback"
            data-img-fallback="/images/alliance-default.png"
          />
        </div>
      </div>
    </button>
    """
  end

  defp ship_render(ship_type_id) when is_integer(ship_type_id) and ship_type_id > 0,
    do: EveImages.type_render(ship_type_id, 64)

  defp ship_render(_), do: nil

  defp ship_fallback(ship_type_id) when is_integer(ship_type_id) and ship_type_id > 0,
    do: EveImages.type_icon(ship_type_id, 64)

  defp ship_fallback(_ship_type_id), do: nil

  defp portrait(%{eve_id: eve_id}) when is_integer(eve_id) and eve_id > 0,
    do: EveImages.character_portrait(eve_id, 64)

  defp portrait(_), do: "/images/alliance-default.png"

  def avatar_class("lg"), do: "w-12 rounded-xl"
  def avatar_class(_), do: "w-8 rounded-lg"

  defp ship_button_class("lg"),
    do:
      "pointer-events-auto flex size-12 shrink-0 items-center justify-center rounded-xl p-0 hover:cursor-pointer hover:bg-base-300"

  defp ship_button_class(_),
    do:
      "pointer-events-auto flex size-8 shrink-0 items-center justify-center rounded-lg p-0 hover:cursor-pointer hover:bg-base-300"

  defp ship_image_class("lg"), do: "size-12 object-contain"
  defp ship_image_class(_), do: "size-8 object-contain"

  defp ship_title(%{ship_on_chain: false, name: name}), do: "Show #{name}'s ship on chain"
  defp ship_title(%{name: name}), do: "Hide #{name}'s ship on chain"

  defp character_title(%{character_on_chain: false, name: name}),
    do: "Show #{name} on chain"

  defp character_title(%{name: name}),
    do: "Hide #{name}'s character and ship on chain"
end

defmodule ZtripwireWeb.MaskAvatarComponents do
  use Phoenix.Component

  import ZtripwireWeb.CharacterVisibilityComponents, only: [avatar_class: 1]

  alias Ztripwire.EveImages

  attr :id, :string, required: true
  attr :mask, :map, required: true
  attr :dot, :string, default: "avatar-offline"
  attr :size, :string, default: "sm", values: ["sm", "lg"]
  attr :demo?, :boolean, default: false

  def mask_avatar(assigns) do
    ~H"""
    <div class={["avatar shrink-0", @dot]}>
      <div class={avatar_class(@size)}>
        <img
          id={@id}
          src={mask_image(@mask, @demo?)}
          alt=""
          loading="lazy"
          phx-hook="ImageFallback"
          data-img-fallback="/images/alliance-default.png"
        />
      </div>
    </div>
    """
  end

  def mask_image(%{kind: "corporation"}, true), do: "/images/alliance-default.png"

  def mask_image(%{kind: "corporation", eve_owner_id: id}, _demo?) when is_integer(id),
    do: EveImages.corporation_logo(id, 64)

  def mask_image(%{kind: "alliance", eve_owner_id: id}, _demo?) when is_integer(id),
    do: EveImages.alliance_logo(id, 64)

  def mask_image(_mask, _demo?), do: "/images/alliance-default.png"
end

defmodule ZtripwireWeb.PresenceHelpers do
  def presence(%{eve_id: eve_id}, presences), do: Map.get(presences || %{}, eve_id, %{})

  def presence_field(presences, character, key),
    do: Map.get(presence(character, presences), key)

  def tracked?(%{tracked: false}), do: false
  def tracked?(_character), do: true

  def tracking_title(%{name: name, tracked: false}), do: "Track #{name} on map"
  def tracking_title(%{name: name}), do: "Stop tracking #{name} on map"
end
