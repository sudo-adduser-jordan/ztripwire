defmodule ZtripwireWeb.FormHelpersTest do
  use ExUnit.Case, async: true

  alias ZtripwireWeb.FormHelpers

  test "parse_id/1 ignores non-string payloads" do
    assert FormHelpers.parse_id("42") == 42
    assert FormHelpers.parse_id(42) == 42
    assert FormHelpers.parse_id("4.2") == nil
    assert FormHelpers.parse_id(%{"id" => 1}) == nil
    assert FormHelpers.parse_id([1]) == nil
    assert FormHelpers.parse_id(nil) == nil
  end
end
