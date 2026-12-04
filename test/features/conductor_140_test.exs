defmodule Conductor.Features.Conductor140Test do
  # dendral/conductor#140: no Gitea adapter test depends on how fast the machine answers. In CI, one twin answer
  # slower than the suite-wide receive_timeout of 1 s made `Gitea.add/2` and `Gitea.pull_request/1` raise, and a rerun
  # passed. A run here is one round of the Gitea calls that flaked in CI (the add of a Card to a column, the read of its
  # pull request and CI, the add of a label), in an order that a random seed picks, against a test org of its own. A
  # busy loop on each scheduler keeps the CPU busy for all 50 runs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the busy loops take every scheduler, so no other test runs beside this one.
  use Cabbage.Feature, async: false, file: "conductor-140.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  @runs 50

  defgiven ~r/^the Gitea adapter tests in test\/conductor\/adapters\/git_host\/\z/, _, _ do
    assert "test/conductor/adapters/git_host/gitea/add_test.exs" in Path.wildcard(
             "test/conductor/adapters/git_host/**/*_test.exs"
           )

    {:ok, %{calls: [&add/1, &pull_request/1, &add_label/1]}}
  end

  defwhen ~r/^they run 50 times with random seeds while the CPU is busy\z/, _, %{calls: calls} do
    busy = for _ <- 1..System.schedulers_online(), do: spawn(&spin/0)
    on_exit(fn -> Enum.each(busy, &Process.exit(&1, :kill)) end)

    results =
      for _ <- 1..@runs do
        seed = :rand.uniform(1_000_000)
        :rand.seed(:exsss, {seed, seed, seed})
        {seed, run(Enum.shuffle(calls))}
      end

    Enum.each(busy, &Process.exit(&1, :kill))
    {:ok, %{results: results}}
  end

  defthen ~r/^each run passes\z/, _, %{results: results} do
    assert length(results) == @runs
    assert Enum.reject(results, fn {_seed, result} -> result == :ok end) == []
  end

  defthen ~r/^no test config sets a receive_timeout for all Gitea calls\z/, _, _ do
    options = Application.fetch_env!(:conductor, Gitea)[:req_options] || []
    refute Keyword.has_key?(options, :receive_timeout)
    refute Keyword.has_key?(options, :connect_options)
  end

  # One run: each call against a new test org. An exception, such as a Req.TransportError timeout, fails the run.
  defp run(calls) do
    Twin.new_org()
    card = Twin.add_card()
    Twin.take_off_board(card)
    Twin.open_pull_request(card, "c0ffee1")
    Twin.ci(card, "success")

    Enum.reduce_while(calls, :ok, fn call, :ok ->
      case call.(card) do
        :ok -> {:cont, :ok}
        other -> {:halt, other}
      end
    end)
  rescue
    exception -> {:raised, Exception.message(exception)}
  end

  defp add(card) do
    with :ok <- Gitea.add(card, "Draft"), do: if(Twin.column(card) == "Draft", do: :ok)
  end

  defp pull_request(card) do
    case Gitea.pull_request(card) do
      {:ok, %{head: "c0ffee1", ci: "success"}} -> :ok
      other -> other
    end
  end

  defp add_label(card), do: Gitea.add_label(card, "Building")

  defp spin, do: spin()
end
