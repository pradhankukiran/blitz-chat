defmodule BlitzChatWeb.ApiSpecTest do
  use ExUnit.Case, async: true

  test "server URL does not duplicate the API version prefix" do
    spec = BlitzChatWeb.ApiSpec.spec()

    assert Enum.any?(Map.keys(spec.paths), &String.starts_with?(&1, "/api/v1/"))
    assert Enum.map(spec.servers, & &1.url) == ["/"]
  end
end
