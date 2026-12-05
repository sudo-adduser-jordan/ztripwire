defmodule Ztripwire.Settings do
  alias Ztripwire.Accounts.Character
  alias Ztripwire.Repo
  alias Ztripwire.Settings.UserSettings

  @map_keys [
    :map_layout,
    :show_row_guides,
    :show_row_counts,
    :show_jump_lines,
    :show_line_glow,
    :show_node_badges,
    :line_weight,
    :node_spacing,
    :node_roundness,
    :map_scale,
    :background_image
  ]

  @widget_keys Ztripwire.Layouts.visibility_keys() |> Map.values()

  @assign_keys @map_keys ++
                 @widget_keys ++
                 [
                   :show_background_image,
                   :show_background_video,
                   :grid_locked,
                   :include_thera,
                   :show_all,
                   :show_favorites,
                   :chart_range,
                   :chart_view,
                   :signature_sort_column,
                   :signature_sort_dir,
                   :signature_columns,
                   :favorite_systems,
                   :active_layout
                 ]

  def get(%Character{id: id}), do: get(id)

  def get(id) when is_integer(id) do
    case Repo.get_by(UserSettings, character_id: id) do
      %UserSettings{} = settings ->
        settings

      nil ->
        case Repo.insert(%UserSettings{character_id: id}, on_conflict: :nothing) do
          {:ok, %UserSettings{id: new_id} = settings} when is_integer(new_id) and new_id > 0 ->
            settings

          _ ->
            Repo.get_by!(UserSettings, character_id: id)
        end
    end
  end

  def update(%UserSettings{} = settings, attrs) do
    settings
    |> UserSettings.changeset(normalize(attrs))
    |> Repo.update()
  end

  def update(%Character{} = character, attrs), do: update(get(character), attrs)

  def update(id, attrs) when is_integer(id), do: update(get(id), attrs)

  def assigns(%Character{} = character), do: assigns(get(character))

  def assigns(id) when is_integer(id), do: assigns(get(id))

  def assigns(%UserSettings{} = settings) do
    settings
    |> Map.from_struct()
    |> Map.take(@assign_keys)
    |> Map.put(:chart_hidden, MapSet.new(settings.chart_hidden || []))
  end

  def map_defaults, do: Map.take(%UserSettings{}, @map_keys)

  def change(%UserSettings{} = settings, attrs) do
    settings
    |> UserSettings.changeset(normalize(attrs))
    |> Ecto.Changeset.apply_action(:update)
  end

  def change(%Character{} = character, attrs), do: change(get(character), attrs)

  defp normalize(attrs) do
    attrs
    |> normalize_set(:chart_hidden)
    |> normalize_set(:favorite_systems)
  end

  defp normalize_set(attrs, key) do
    case Map.get(attrs, key) do
      %MapSet{} = set -> Map.put(attrs, key, MapSet.to_list(set))
      _ -> attrs
    end
  end
end
