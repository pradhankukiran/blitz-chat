defmodule BlitzChat.RateLimiter do
  @moduledoc """
  Application-wide Hammer rate limiter backed by ETS.
  """
  use Hammer, backend: :ets
end
