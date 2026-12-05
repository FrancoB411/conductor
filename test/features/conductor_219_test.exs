defmodule Conductor.Features.Conductor219Test do
  # dendral/conductor#219: each guide quotes the Owner's rule it serves, states its current rule itself, and links the
  # decision log once; the log names the current record of each topic. Each step reads the Markdown files of guides/
  # and docs/decisions/, so a guide that loses its quote, links a single record, or a record that the log does not list,
  # fails CI. The steps check the structure only; the Owner reviews the wording.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-219.feature"

  @log "docs/decisions/README.md"

  # The quote line: the Owner's words in double quotes, then the source: the Owner and the day the Owner said them.
  @quote ~r/^> "[^"]+" \(the Owner, \d{4}-\d{2}-\d{2}\)\z/

  # Scenario: A guide opens with the Owner's rule
  # Scenario: A guide links the decision log once

  defgiven ~r/^a guide in guides\/\z/, _, _ do
    guides = Path.wildcard("guides/**/*.md") -- ["guides/README.md"]
    assert guides != []
    {:ok, %{guides: guides}}
  end

  defwhen ~r/^an agent reads its "Purpose and Goals"\z/, _, %{guides: guides} do
    {:ok, %{first_lines: Map.new(guides, &{&1, first_line_of_purpose(&1)})}}
  end

  defthen ~r/^its first line quotes the one Owner rule that the guide serves, in the Owner's words, with its source\z/,
          _,
          %{guides: guides, first_lines: first_lines} do
    for guide <- guides do
      line = first_lines[guide]
      assert line, "#{guide} has a \"Purpose and Goals\" section with text"

      assert line =~ @quote,
             "#{guide}: the first line of \"Purpose and Goals\" quotes the Owner: #{line}"

      quotes = for l <- String.split(File.read!(guide), "\n"), l =~ ~r/^> ".*\(the Owner,/, do: l
      assert length(quotes) == 1, "#{guide} quotes one Owner rule, not #{length(quotes)}"
    end
  end

  defwhen ~r/^the guide test runs\z/, _, %{guides: guides} do
    {:ok, %{links: Map.new(guides, &{&1, decision_links(&1)})}}
  end

  defthen ~r/^the guide has exactly one link to the decision log and no link to a single record\z/,
          _,
          %{links: links} do
    for {guide, targets} <- links do
      assert Enum.count(targets, &(&1 == @log)) == 1,
             "#{guide} links the decision log once: #{inspect(targets)}"

      assert Enum.reject(targets, &(&1 == @log)) == [],
             "#{guide} links a single record: #{inspect(targets)}"

      assert File.regular?(@log)
    end
  end

  # Scenario: The log shows the current record

  defgiven ~r/^a topic with more than one record\z/, _, _ do
    rows = topic_rows()
    assert Enum.any?(rows, &(&1.earlier != [])), "the log has a topic with more than one record"
    {:ok, %{rows: rows}}
  end

  defwhen ~r/^an agent reads the decision log\z/, _, %{rows: rows} do
    {:ok, %{listed: rows |> Enum.flat_map(&(&1.current ++ &1.earlier)) |> MapSet.new()}}
  end

  defthen ~r/^the log names the one record that holds the current rule for that topic\z/,
          _,
          %{rows: rows, listed: listed} do
    for row <- rows do
      assert [current] = row.current,
             "the topic #{row.topic} names one current record: #{inspect(row.current)}"

      refute current in row.earlier,
             "the topic #{row.topic} names its current record as earlier too"

      for record <- row.current ++ row.earlier,
          do: assert(File.regular?(Path.join("docs/decisions", record)), "#{record} exists")
    end

    records =
      for file <- Path.wildcard("docs/decisions/*.md"), file != @log, do: Path.basename(file)

    assert records -- MapSet.to_list(listed) == [], "the log lists every record under a topic"
  end

  # The first line with text under the heading "Purpose and Goals", or nil.
  defp first_line_of_purpose(guide) do
    guide
    |> File.read!()
    |> String.split("\n")
    |> Enum.drop_while(&(not (&1 =~ ~r/^#+ (\d+\. )?Purpose and Goals\z/)))
    |> Enum.drop(1)
    |> Enum.find(&(String.trim(&1) != ""))
  end

  # Each link of a guide that points into docs/decisions/, resolved from the repo root. A link to the folder counts as a
  # link to the log.
  defp decision_links(guide) do
    for [_, target] <- Regex.scan(~r/\]\(([^)#\s]+)(?:#[^)]*)?\)/, File.read!(guide)),
        path = resolve(guide, target),
        String.starts_with?(path, "docs/decisions"),
        do: if(path in ["docs/decisions", "docs/decisions/"], do: @log, else: path)
  end

  defp resolve(guide, target) do
    case Regex.run(~r{/dendral/conductor/src/branch/[^/]+/(.+)\z}, target) do
      [_, path] ->
        path

      nil ->
        if target =~ "://",
          do: target,
          else:
            guide
            |> Path.dirname()
            |> Path.join(target)
            |> Path.expand()
            |> Path.relative_to_cwd()
    end
  end

  # The rows of the topic table of the log: | Topic | Current record | Earlier records |.
  defp topic_rows do
    for line <- String.split(File.read!(@log), "\n"),
        [_, topic, current, earlier] <- [
          Regex.run(~r/^\| ([^|]+) \| ([^|]*) \| ([^|]*) \|\z/, line)
        ],
        not (topic =~ ~r/^(Topic|-+)\z/),
        do: %{topic: topic, current: records(current), earlier: records(earlier)}
  end

  defp records(cell), do: for([_, file] <- Regex.scan(~r/\]\(([^)]+\.md)\)/, cell), do: file)
end
