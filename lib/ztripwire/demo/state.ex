defmodule Ztripwire.Demo.State do
  defstruct character: nil,
            characters: [],
            character_pool: [],
            locations: %{},
            masks: [],
            maps: [],
            systems: [],
            connections: [],
            signatures: [],
            comments: [],
            stats: [],
            activities: [],
            members: %{},
            mask_corporations: %{},
            branding: nil,
            settings: nil,
            layouts: [],
            view_positions: %{},
            next_id: 1,
            tracking?: true

  def take_id(%__MODULE__{} = state) do
    {state.next_id, %{state | next_id: state.next_id + 1}}
  end
end
