defmodule Ztripwire.Repo.Migrations.CreateUsers do
  use Ecto.Migration

  def up do
    create table(:users) do
      timestamps(type: :utc_datetime)
    end

    alter table(:characters) do
      add :user_id, references(:users, on_delete: :nilify_all)
    end

    create index(:characters, [:user_id])

    flush()

    backfill_users_from_owner_hash()
    backfill_users_for_singles()
  end

  def down do
    drop index(:characters, [:user_id])

    alter table(:characters) do
      remove :user_id
    end

    drop table(:users)
  end

  defp backfill_users_from_owner_hash do
    {:ok, %{rows: rows}} =
      Ztripwire.Repo.query(
        "SELECT DISTINCT owner_hash FROM characters WHERE owner_hash IS NOT NULL AND owner_hash != '' AND user_id IS NULL",
        []
      )

    Enum.each(rows, fn [hash] ->
      {:ok, %{rows: [[user_id]]}} =
        Ztripwire.Repo.query(
          "INSERT INTO users (inserted_at, updated_at) VALUES (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) RETURNING id",
          []
        )

      Ztripwire.Repo.query(
        "UPDATE characters SET user_id = ? WHERE owner_hash = ? AND user_id IS NULL",
        [user_id, hash]
      )
    end)
  end

  defp backfill_users_for_singles do
    {:ok, %{rows: rows}} =
      Ztripwire.Repo.query("SELECT id FROM characters WHERE user_id IS NULL", [])

    Enum.each(rows, fn [id] ->
      {:ok, %{rows: [[user_id]]}} =
        Ztripwire.Repo.query(
          "INSERT INTO users (inserted_at, updated_at) VALUES (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), strftime('%Y-%m-%dT%H:%M:%SZ', 'now')) RETURNING id",
          []
        )

      Ztripwire.Repo.query("UPDATE characters SET user_id = ? WHERE id = ?", [user_id, id])
    end)
  end
end
