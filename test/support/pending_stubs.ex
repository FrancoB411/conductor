defmodule Conductor.PendingStubs do
  @moduledoc """
  Reads the pending stubs of test/features/ (conductor#138): each `pending "<scenario>"` of a module that uses
  `Conductor.PendingFeature`, with the comment above it. The comment holds the Card (`@tag card: <n>` and the line
  `# Card: <link>`), the guide section (`# Design: guides/<file>.md#<anchor> ...`) and the instructions (the other
  lines). `check_cards/2` fails each stub whose Card is closed, and `main/0` runs that check in CI with the state of
  each Card from the Git host, so a stub never outlives its Card.
  """

  @card_link "https://git.dendral.net/dendral/conductor/issues/"

  defstruct [:file, :line, :card, :scenario, :link, :guide, instructions: []]

  @doc "The link of a Card, `#{@card_link}<n>`."
  def card_link(card), do: @card_link <> Integer.to_string(card)

  @doc "Every stub of the `conductor_<n>_test.exs` files under `dir`, in file order."
  def list(dir \\ Conductor.Features.dir()) do
    for file <- Enum.sort(Path.wildcard(Path.join(dir, "conductor_*_test.exs"))),
        text = File.read!(file),
        text =~ "use Conductor.PendingFeature",
        stub <- stubs_of(file, text),
        do: stub
  end

  defp stubs_of(file, text) do
    lines = text |> String.split("\n") |> Enum.with_index(1)

    for {line, number} <- lines,
        [_, scenario] <- [Regex.run(~r/^\s*pending "(.*)"\s*\z/, line)] do
      stub(
        %__MODULE__{file: file, line: number, scenario: scenario},
        comment_above(lines, number)
      )
    end
  end

  # The stub with the items of the comment above its `pending` line.
  defp stub(stub, comment) do
    %{
      stub
      | card: first(comment, ~r/^@tag card: (\d+)\z/, &String.to_integer/1),
        link: first(comment, ~r/^# Card: (\S+)\z/),
        guide: first(comment, ~r/^# Design: .*?(guides\/[\w\-.\/]+\.md#[\w\-]+)/),
        instructions: for("# " <> text <- comment, not (text =~ ~r/^(Card|Design): /), do: text)
    }
  end

  # The `#` and `@tag` lines right above line `number`, in order.
  defp comment_above(lines, number) do
    lines
    |> Enum.take(number - 1)
    |> Enum.reverse()
    |> Enum.map(fn {line, _} -> String.trim(line) end)
    |> Enum.take_while(&(&1 =~ ~r/^(#|@tag )/))
    |> Enum.reverse()
  end

  defp first(comment, regex, read \\ & &1) do
    Enum.find_value(comment, fn line ->
      case Regex.run(regex, line) do
        [_, value] -> read.(value)
        nil -> nil
      end
    end)
  end

  @doc "True when `guides/<file>.md#<anchor>` names a heading of that guide, by the anchor the Git host makes of it."
  def guide_section_exists?(guide) do
    with [path, anchor] <- String.split(guide, "#", parts: 2),
         {:ok, text} <- File.read(path) do
      headings =
        for line <- String.split(text, "\n"),
            [_, heading] <- [Regex.run(~r/^#+ (.+)\z/, line)],
            do: heading

      anchor in Enum.map(headings, &anchor/1)
    else
      _ -> false
    end
  end

  defp anchor(heading) do
    heading
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9 \-_]/, "")
    |> String.replace(" ", "-")
  end

  @doc """
  `:ok`, or `{:error, message}` that names each stub whose Card `state_of` gives as `:closed`, and each Card whose
  state it cannot give (`{:error, reason}`).
  """
  def check_cards(stubs, state_of) do
    states = stubs |> Enum.map(& &1.card) |> Enum.uniq() |> Map.new(&{&1, state_of.(&1)})

    closed =
      for stub <- stubs, states[stub.card] == :closed do
        "#{stub.file}:#{stub.line} #{inspect(stub.scenario)}: card #{stub.card} is closed, so the stub goes"
      end

    unread =
      for {card, {:error, reason}} <- states, do: "card #{card}: no state (#{inspect(reason)})"

    case closed ++ unread do
      [] -> :ok
      lines -> {:error, Enum.join(lines, "\n")}
    end
  end

  @doc """
  The CI check: reads the state of each Card that a stub names from the Git host (`GITEA_URL`, `GITEA_TOKEN` and
  `GITEA_REPOSITORY`, which Gitea Actions gives), prints each stub whose Card is closed, and exits 1 on one.
  """
  def main do
    {:ok, _} = Application.ensure_all_started(:req)
    url = System.get_env("GITEA_URL", "http://127.0.0.1:3000")
    token = System.fetch_env!("GITEA_TOKEN")
    repo = System.get_env("GITEA_REPOSITORY", "dendral/conductor")
    stubs = list()

    case check_cards(stubs, &git_host_state(url, token, repo, &1)) do
      :ok ->
        IO.puts("#{length(stubs)} pending stubs, each of an open card")

      {:error, message} ->
        IO.puts(message)
        System.halt(1)
    end
  end

  defp git_host_state(url, token, repo, card) do
    case Req.get("#{url}/api/v1/repos/#{repo}/issues/#{card}",
           headers: [authorization: "token " <> token]
         ) do
      {:ok, %{status: 200, body: %{"state" => "closed"}}} -> :closed
      {:ok, %{status: 200, body: %{"state" => "open"}}} -> :open
      {:ok, %{status: status}} -> {:error, status}
      {:error, reason} -> {:error, reason}
    end
  end
end
