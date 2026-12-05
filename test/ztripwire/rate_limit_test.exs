defmodule Ztripwire.RateLimitTest do
  use ExUnit.Case, async: false

  defp bucket do
    :"rate_limit_test_#{System.unique_integer([:positive])}"
  end

  test "allows hits up to the limit and reports the retry window" do
    name = bucket()

    assert {:ok, 2} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 3, 60_000)
    assert {:ok, 1} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 3, 60_000)
    assert {:ok, 0} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 3, 60_000)
    assert {:error, retry_after} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 3, 60_000)
    assert retry_after > 0 and retry_after <= 60_000
  end

  test "isolates counters per key and per bucket" do
    name = bucket()

    assert {:ok, 0} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 1, 60_000)
    assert {:error, _} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 1, 60_000)
    assert {:ok, 0} = Ztripwire.RateLimit.hit(name, "5.6.7.8", 1, 60_000)
    assert {:ok, 0} = Ztripwire.RateLimit.hit(bucket(), "1.2.3.4", 1, 60_000)
  end

  test "reset clears every counter" do
    name = bucket()

    assert {:ok, 0} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 1, 60_000)
    assert {:error, _} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 1, 60_000)

    assert :ok = Ztripwire.RateLimit.reset()
    assert {:ok, 0} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 1, 60_000)
  end

  test "rejects non-positive limits and windows without counting" do
    name = bucket()

    assert {:error, 0} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 0, 60_000)
    assert {:error, 0} = Ztripwire.RateLimit.hit(name, "1.2.3.4", -1, 60_000)
    assert {:error, 0} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 3, 0)
    assert {:ok, 2} = Ztripwire.RateLimit.hit(name, "1.2.3.4", 3, 60_000)
  end

  test "accepts any term as a key" do
    name = bucket()

    assert {:ok, 0} = Ztripwire.RateLimit.hit(name, nil, 1, 60_000)
    assert {:error, _} = Ztripwire.RateLimit.hit(name, nil, 1, 60_000)
  end
end
