defmodule Ztripwire.Demo.State do
  defstruct character: nil,
            masks: [],
            maps: [],
            systems: [],
            connections: [],
            signatures: [],
            comments: [],
            stats: [],
            members: %{},
            mask_corporations: %{},
            settings: nil,
            layouts: [],
            next_id: 1,
            tracking?: true

  def take_id(%__MODULE__{} = state) do
    {state.next_id, %{state | next_id: state.next_id + 1}}
  end
end
