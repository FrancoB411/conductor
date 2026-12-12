defmodule Conductor.Core.EngineerLimitTest do
  @moduledoc """
  The runtime Settings of the Engineer limit and the rate rule (conductor#203; lib/conductor/core/engineer_limit.ex):
  the limit moves by one, once for each week, between 1 and the maximum.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.EngineerLimit

  doctest EngineerLimit

  @start EngineerLimit.settings(%{})

  describe "settings/1" do
    test "a saved number replaces its start value, and a text that is no number keeps it" do
      assert EngineerLimit.settings(%{}) == @start

      assert EngineerLimit.settings(%{
               "max_engineers" => "8",
               "rate_up_below" => "ten",
               "other" => "1"
             }) ==
               %{@start | "max_engineers" => 8}
    end
  end

  describe "the share of the workstation (conductor#456)" do
    test "each Engineer starts with 4 schedulers, and 3 heavy runs go at once" do
      assert @start["schedulers_per_engineer"] == 4
      assert @start["heavy_runs_at_once"] == 3
    end

    test "the Owner changes each one within its range" do
      assert {:ok, %{"schedulers_per_engineer" => 2, "heavy_runs_at_once" => 5}} =
               EngineerLimit.check(@start, %{
                 "schedulers_per_engineer" => 2,
                 "heavy_runs_at_once" => 5
               })

      assert {:error, reasons} =
               EngineerLimit.check(@start, %{
                 "schedulers_per_engineer" => 0,
                 "heavy_runs_at_once" => 21
               })

      assert Map.keys(reasons) == ["heavy_runs_at_once", "schedulers_per_engineer"]
    end
  end

  describe "check/2" do
    test "a change in range gives all the Settings with the change" do
      assert EngineerLimit.check(@start, %{"max_engineers" => 4, "max_running_cards" => 4}) ==
               {:ok, %{@start | "max_engineers" => 4, "max_running_cards" => 4}}
    end

    test "each value out of range, or that is no whole number, gets its reason" do
      assert {:error, reasons} =
               EngineerLimit.check(@start, %{
                 "max_engineers" => 0,
                 "rate_up_below" => -1,
                 "rate_down_above" => "25"
               })

      assert Map.keys(reasons) == [
               "max_engineers",
               "max_running_cards",
               "rate_down_above",
               "rate_up_below"
             ]
    end

    test "a maximum under the limit refuses the limit, and the low threshold stays under the high one" do
      assert {:error,
              %{"max_running_cards" => "The limit is a whole number from 1 to the maximum, 2."}} =
               EngineerLimit.check(@start, %{"max_engineers" => 2})

      assert {:error, %{"rate_down_above" => _reason}} =
               EngineerLimit.check(@start, %{"rate_up_below" => 25})
    end

    test "a name of no Setting gets its reason, with the names of the Settings" do
      assert {:error, %{"limit_moved_in" => reason}} =
               EngineerLimit.check(@start, %{"limit_moved_in" => "2026-W49"})

      assert reason =~ "max_running_cards, max_engineers, rate_up_below, rate_down_above"
    end
  end

  describe "follow/3, the rate rule" do
    test "a rate over the high threshold lowers the limit by one, never below 1" do
      assert {:move, 5, _text} = EngineerLimit.follow(@start, nil, week(0.26))
      assert EngineerLimit.follow(%{@start | "max_running_cards" => 1}, nil, week(0.9)) == :stay
    end

    test "a rate under the low threshold raises the limit by one, never above the maximum" do
      assert {:move, 4, text} =
               EngineerLimit.follow(%{@start | "max_running_cards" => 3}, "2026-W48", week(0.05))

      assert text ==
               "Conductor raised the limit from 3 to 4: the change failure rate of 2026-W49 was 5%."

      assert EngineerLimit.follow(@start, nil, week(0.0)) == :stay
    end

    test "a rate between the thresholds, or at one, keeps the limit" do
      for rate <- [0.1, 0.12, 0.25],
          do: assert(EngineerLimit.follow(@start, nil, week(rate)) == :stay)
    end

    test "the limit moves once for each week, and never for a week with no merge" do
      assert EngineerLimit.follow(@start, "2026-W49", week(0.9)) == :stay
      assert EngineerLimit.follow(@start, nil, %{period: "2026-W49", rate: nil}) == :stay
      assert EngineerLimit.follow(@start, nil, %{period: nil, rate: nil}) == :stay
    end
  end

  defp week(rate), do: %{period: "2026-W49", rate: rate}
end
