defmodule BlitzChat.PushTest do
  use ExUnit.Case, async: true

  test "returns not_configured when FCM dispatcher is not started" do
    assert BlitzChat.Push.notify(["device-token"], "Title", "Body") == {:error, :not_configured}
  end
end
