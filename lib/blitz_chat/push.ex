defmodule BlitzChat.Push do
  @moduledoc """
  FCM push dispatcher backed by Pigeon. Started only when FCM credentials are configured.
  """
  use Pigeon.Dispatcher, otp_app: :blitz_chat

  def notify(tokens, title, body) when is_list(tokens) do
    if Process.whereis(__MODULE__) do
      Enum.map(tokens, fn token ->
        Pigeon.FCM.Notification.new({:token, token}, %{"title" => title, "body" => body})
        |> push()
      end)
    else
      {:error, :not_configured}
    end
  end

  def notify(_token, _title, _body), do: {:error, :invalid_tokens}
end
