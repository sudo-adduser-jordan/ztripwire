defmodule Ztripwire.Repo.Migrations.AddSignatureTableSettings do
  use Ecto.Migration

  def change do
    alter table(:user_settings) do
      add :signature_sort_column, :string
      add :signature_sort_dir, :string, null: false, default: "asc"
      add :signature_columns, :map
    end
  end
end
