defmodule ZtripwireWeb.AuthController do
  use ZtripwireWeb, :controller

  alias Ztripwire.SSO
  alias ZtripwireWeb.Plugs.WideEvent
  alias ZtripwireWeb.SessionUser

  @detail_limit 120

  plug :require_sso when action in [:request, :callback, :delete]
  plug :restore_state_param when action in [:callback]
  plug :require_state_param when action in [:callback]
  plug Ueberauth

  defp require_sso(conn, _opts) do
    if SSO.demo?() do
      conn
      |> WideEvent.put(sso: %{outcome: "disabled"})
      |> put_flash(:info, "EVE SSO is not configured, demo mode is active")
      |> redirect(to: ~p"/")
      |> halt()
    else
      conn
    end
  end

  defp restore_state_param(conn, _opts) do
    case SSO.state_param(conn) do
      nil -> conn
      state -> put_private(conn, :ueberauth_state_param, state)
    end
  end

  defp require_state_param(conn, _opts) do
    expected = SSO.state_param(conn)
    provided = conn.params["state"]

    if is_binary(expected) and is_binary(provided) and
         Plug.Crypto.secure_compare(provided, expected) do
      conn
    else
      conn
      |> WideEvent.put(
        sso: %{
          outcome: "invalid_state",
          has_code: is_binary(conn.params["code"]),
          param_keys: conn.params |> Map.keys() |> Enum.sort(),
          state_cookie: Map.has_key?(conn.req_cookies, "ueberauth.state_param")
        }
      )
      |> put_flash(:error, "EVE SSO login failed: login session expired, sign in again")
      |> redirect(to: "/")
      |> halt()
    end
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "You have been logged out!")
    |> clear_session()
    |> redirect(to: "/")
  end

  def request(conn, _params), do: conn

  def callback(%{assigns: %{ueberauth_auth: auth}} = conn, _params) do
    token = auth.credentials && auth.credentials.token

    case Ztripwire.SSO.JWT.verify(token, subject: auth.uid) do
      {:ok, _claims} ->
        login(conn, auth)

      {:error, reason} ->
        Ztripwire.Log.error(%{
          event: "sso_token_invalid",
          eve_id: auth.uid,
          outcome: "error",
          error: Ztripwire.Log.error_from(reason),
          request_id: request_id()
        })

        conn
        |> WideEvent.put(
          sso: %{outcome: "token_invalid"},
          error: Ztripwire.Log.error_from(reason)
        )
        |> put_flash(:error, "EVE SSO login failed: token verification failed")
        |> redirect(to: "/")
    end
  end

  def callback(%{assigns: %{ueberauth_failure: failure}} = conn, _params) do
    details = failure_message(failure)

    conn
    |> WideEvent.put(
      sso: %{
        outcome: "failure",
        provider: failure.provider,
        strategy: failure.strategy,
        message_keys: Enum.map(failure.errors, & &1.message_key),
        messages: Enum.map(failure.errors, &log_message(&1.message)),
        has_code: is_binary(conn.params["code"]),
        param_keys: conn.params |> Map.keys() |> Enum.sort(),
        state_cookie: Map.has_key?(conn.req_cookies, "ueberauth.state_param"),
        sso_error: conn.params["error"],
        sso_error_description: conn.params["error_description"]
      }
    )
    |> put_flash(:error, "EVE SSO login failed: #{details}")
    |> redirect(to: "/")
  end

  defp login(conn, auth) do
    previous = Ztripwire.Accounts.get_character_by_eve_id(auth.uid)
    current = current_session_character(conn)

    case Ztripwire.Accounts.upsert_character_from_ueberauth(auth, current) do
      {:ok, character} ->
        {character, owner_changed?} = handle_owner_change(previous, character)

        Task.Supervisor.start_child(Ztripwire.TaskSupervisor, fn ->
          Ztripwire.SyncServer.sync_character(character)
        end)

        poller = start_poller(character)
        {character, admin} = sync_admin(character)
        Ztripwire.Accounts.bump_stats(character.id, login_count: 1)

        conn
        |> WideEvent.put(
          sso: %{
            outcome: "success",
            eve_id: character.eve_id,
            name: character.name,
            corporation_id: character.corporation_id,
            new_character: is_nil(previous),
            owner_changed: owner_changed?,
            admin: admin,
            poller: poller,
            session_renewed: true
          }
        )
        |> configure_session(renew: true)
        |> SessionUser.put(character)
        |> redirect(to: "/Jita")

      {:error, changeset} ->
        Ztripwire.Log.error(%{
          event: "sso_character_store_failed",
          eve_id: auth.uid,
          outcome: "error",
          error: Ztripwire.Log.error_from(changeset),
          request_id: request_id()
        })

        conn
        |> WideEvent.put(
          sso: %{outcome: "store_failed", eve_id: auth.uid},
          error: Ztripwire.Log.error_from(changeset)
        )
        |> put_flash(:error, "EVE SSO login failed: could not store the character")
        |> redirect(to: "/")
    end
  end

  defp current_session_character(conn) do
    case SessionUser.get(get_session(conn)) do
      %{id: eve_id} -> Ztripwire.Accounts.get_character_by_eve_id(eve_id)
      _ -> nil
    end
  end

  defp start_poller(character) do
    if Map.get(character, :tracked, true) do
      case Ztripwire.Tracking.ensure_poller(character) do
        {:ok, _pid} ->
          :started

        {:error, reason} ->
          Ztripwire.Log.error(%{
            event: "poller_start_failed",
            eve_id: character.eve_id,
            outcome: "error",
            source: :sso_login,
            error: Ztripwire.Log.error_from(reason),
            request_id: request_id()
          })

          :failed
      end
    else
      :untracked
    end
  end

  defp handle_owner_change(previous, character) do
    if Ztripwire.Accounts.owner_changed?(previous, character) do
      case Ztripwire.Accounts.update_character(character, %{is_admin: false}) do
        {:ok, updated} -> {updated, true}
        _ -> {character, true}
      end
    else
      {character, false}
    end
  end

  defp sync_admin(character) do
    case Ztripwire.Accounts.ensure_admin(character) do
      {:ok, updated} -> {updated, :granted}
      _ -> {character, :none}
    end
  end

  def switch_session(conn, %{"eve_id" => eve_id}) do
    case put_character_session(conn, eve_id) do
      {:ok, conn} -> send_resp(conn, :no_content, "")
      {:error, conn} -> send_resp(conn, :not_found, "")
    end
  end

  def mask_session(conn, %{"id" => id}) do
    with {mask_id, ""} <- Integer.parse(to_string(id)),
         %{} = mask <- find_session_mask(conn, mask_id) do
      conn
      |> WideEvent.put(mask_id: mask.id)
      |> SessionUser.put_mask(mask.id)
      |> send_resp(:no_content, "")
    else
      _ -> send_resp(conn, :not_found, "")
    end
  end

  defp find_session_mask(conn, mask_id) do
    conn
    |> session_characters()
    |> Ztripwire.Masks.list_masks_for_characters()
    |> Enum.find(&(&1.id == mask_id))
  end

  defp session_characters(conn) do
    session = get_session(conn)

    case SessionUser.get(session) do
      %{id: eve_id} ->
        current = Ztripwire.Accounts.get_character_by_eve_id(eve_id)
        session_ids = SessionUser.ids(session)
        session_chars = Ztripwire.Accounts.list_characters_by_eve_ids(session_ids)

        account_chars =
          case current do
            %{} = character -> Ztripwire.Accounts.list_account_characters(character)
            _ -> []
          end

        (session_chars ++ account_chars)
        |> Enum.uniq_by(& &1.id)

      _ ->
        []
    end
  end

  defp put_character_session(conn, eve_id) do
    with {id, ""} <- Integer.parse(to_string(eve_id)),
         %{id: current_eve_id} <- SessionUser.get(get_session(conn)),
         %{} = current <- Ztripwire.Accounts.get_character_by_eve_id(current_eve_id),
         %{} = character <- Ztripwire.Accounts.get_character_by_eve_id(id),
         true <- allowed_switch?(conn, current, character) do
      {:ok, SessionUser.put(conn, character)}
    else
      _ -> {:error, conn}
    end
  end

  defp allowed_switch?(conn, current, target) do
    session_ids = conn |> get_session() |> SessionUser.ids() |> MapSet.new()

    cond do
      MapSet.member?(session_ids, target.eve_id) -> true
      same_user?(current, target) -> true
      true -> false
    end
  end

  defp same_user?(%{user_id: id}, %{user_id: id}) when is_integer(id), do: true

  defp same_user?(%{owner_hash: hash}, %{owner_hash: hash})
       when is_binary(hash) and hash != "",
       do: true

  defp same_user?(_, _), do: false

  defp failure_message(%{errors: errors} = failure) do
    if Enum.any?(errors, &(&1.message_key in ["csrf_attack", "invalid_state"])) do
      "login session expired, sign in again"
    else
      failure_details(failure)
    end
  end

  defp failure_details(%{errors: errors}) do
    case errors |> Enum.map(& &1.message) |> Enum.reject(&is_nil/1) do
      [] -> "unknown error"
      messages -> messages |> Enum.map(&first_line/1) |> Enum.join(", ") |> shorten()
    end
  end

  defp log_message(nil), do: nil
  defp log_message(message), do: message |> first_line() |> shorten()

  defp first_line(message), do: message |> String.split("\n", parts: 2) |> hd() |> String.trim()

  defp shorten(message) do
    if String.length(message) > @detail_limit do
      String.slice(message, 0, @detail_limit) <> "..."
    else
      message
    end
  end

  defp request_id, do: Logger.metadata()[:request_id]
end
