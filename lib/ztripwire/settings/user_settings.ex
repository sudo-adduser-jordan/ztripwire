defmodule Ztripwire.Settings.UserSettings do
  use Ecto.Schema
  import Ecto.Changeset

  @layouts ~w(top bottom left right)
  @chart_ranges ~w(24h 48h week)
  @chart_views ~w(graph feed)
  @signature_sort_dirs ~w(asc desc)
  @node_roundness ~w(square rounded oval)
  @https_url ~r{\Ahttps://[A-Za-z0-9\-._~:/?#\[\]@!$&*+,;=%]+\z}

  schema "user_settings" do
    field :character_id, :integer
    field :map_layout, :string, default: "top"
    field :show_row_guides, :boolean, default: true
    field :show_row_counts, :boolean, default: true
    field :show_jump_lines, :boolean, default: true
    field :show_line_glow, :boolean, default: true
    field :show_node_badges, :boolean, default: true
    field :line_weight, :integer, default: 2
    field :node_spacing, :integer, default: 100
    field :node_roundness, :string, default: "oval"
    field :map_scale, :integer, default: 100
    field :background_image, :string
    field :show_background_image, :boolean, default: true
    field :show_background_video, :boolean, default: true
    field :grid_locked, :boolean, default: true
    field :widget_system, :boolean, default: true
    field :widget_notes, :boolean, default: true
    field :widget_signatures, :boolean, default: true
    field :widget_map, :boolean, default: true
    field :include_thera, :boolean, default: false
    field :show_all, :boolean, default: false
    field :show_favorites, :boolean, default: false
    field :chart_range, :string, default: "24h"
    field :chart_view, :string, default: "graph"
    field :chart_hidden, Ztripwire.EctoTypes.List, inner: :string, default: []
    field :signature_sort_column, :string
    field :signature_sort_dir, :string, default: "asc"
    field :signature_columns, Ztripwire.EctoTypes.List, inner: :string, default: []
    field :favorite_systems, Ztripwire.EctoTypes.List, inner: :integer
    field :active_layout, :string
    field :widget_layout, :map

    timestamps(type: :utc_datetime)
  end

  def changeset(settings, attrs) do
    settings
    |> cast(attrs, [
      :character_id,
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
      :background_image,
      :show_background_image,
      :show_background_video,
      :grid_locked,
      :widget_system,
      :widget_notes,
      :widget_signatures,
      :widget_map,
      :include_thera,
      :show_all,
      :show_favorites,
      :chart_range,
      :chart_view,
      :chart_hidden,
      :signature_sort_column,
      :signature_sort_dir,
      :signature_columns,
      :favorite_systems,
      :active_layout,
      :widget_layout
    ])
    |> validate_inclusion(:map_layout, @layouts)
    |> validate_inclusion(:chart_range, @chart_ranges)
    |> validate_inclusion(:chart_view, @chart_views)
    |> validate_inclusion(:signature_sort_dir, @signature_sort_dirs)
    |> validate_inclusion(:node_roundness, @node_roundness)
    |> validate_number(:line_weight, greater_than_or_equal_to: 1, less_than_or_equal_to: 5)
    |> validate_number(:node_spacing, greater_than_or_equal_to: 50, less_than_or_equal_to: 200)
    |> validate_number(:map_scale, greater_than_or_equal_to: 50, less_than_or_equal_to: 200)
    |> validate_format(:background_image, @https_url, message: "must be an https URL")
    |> validate_length(:background_image, max: 2048)
  end
end
