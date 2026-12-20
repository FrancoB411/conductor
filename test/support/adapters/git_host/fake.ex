defmodule Conductor.Adapters.GitHost.Fake do
  @moduledoc """
  The test GitHost: an in-memory Adapter (an `Agent`) that holds each Card's column, its text, its labels, its
  comments and its pull request, counts each merge and records each move. The tests name it as the GitHost Adapter in config/test.exs, so the Sensors read it and the Commands act
  on it as they would on Gitea.
  """

  # Its own top-level boundary: a test GitHost implements the GitHost Adapter, and nothing else calls it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters, Conductor.Test.CardText],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.GitHost

  alias Conductor.Test.CardText

  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  @doc "A new Card in the Draft column, with no pull request."
  @spec add_card(String.t()) :: :ok
  def add_card(card), do: Agent.update(__MODULE__, &Map.put(&1, card, new_card("Draft")))

  @doc """
  Adds a Card in no column to `column`, as the Gitea module does: it adds nothing for a Card in that column already,
  and refuses a Card in another column.
  """
  @impl true
  def add(card, column) do
    Agent.get_and_update(__MODULE__, fn cards ->
      case cards[card] do
        nil -> {:ok, Map.put(cards, card, new_card(column))}
        %{column: ^column} -> {:ok, cards}
        %{column: other} -> {{:error, {:on_board, other}}, cards}
      end
    end)
  end

  defp new_card(column),
    do: %{
      column: column,
      pull_request: nil,
      merges: 0,
      labels: [],
      moves: [],
      # A text that passes SpecValid (conductor#199), so a Card in Build gets its Engineer.
      body: CardText.valid(),
      state: "open",
      comments: [],
      posts: [],
      files: [],
      # The id of the milestone that holds the Card, nil for none (conductor#425).
      milestone: nil
    }

  @doc "The TechLead writes the Card's text: `body`, the whole text of its issue."
  @spec write_card(String.t(), String.t()) :: :ok
  def write_card(card, body), do: change(card, &%{&1 | body: body})

  @doc "Moves the Card into `column`: the Owner's drag, or the MoveCard Command. It records each move."
  @impl true
  def move(card, column), do: change(card, &%{&1 | column: column, moves: [column | &1.moves]})

  @doc "The Owner takes the Card off the Board: it stays open, in no column (conductor#465)."
  @spec take_off_board(String.t()) :: :ok
  def take_off_board(card), do: change(card, &%{&1 | column: nil})

  @doc "The columns the Card moved into, in order."
  @spec moves(String.t()) :: [String.t()]
  def moves(card), do: Agent.get(__MODULE__, &Enum.reverse(&1[card].moves))

  @doc "The Owner merges the Card's pull request. The merge closes the Card's issue, as Gitea closes it."
  @spec owner_merges(String.t()) :: :ok
  def owner_merges(card),
    do: change(card, &%{put_in(&1, [:pull_request, :merged], true) | state: "closed"})

  @doc """
  The merge of the Card's pull request made the commit `commit` on master, and the statuses on it give the combined
  state `ci` (nil for none), with the red statuses `failed` (conductor#514): such as a smoke test of master that passed,
  failed, or has not run yet. A test that does not call it has a merged pull request with no merge commit.
  """
  @spec put_merge_commit(String.t(), String.t(), String.t() | nil, [String.t()]) :: :ok
  def put_merge_commit(card, commit, ci, failed \\ []),
    do:
      change(card, fn held ->
        held
        |> put_in([:pull_request, :merge_commit], commit)
        |> Map.put(:merge_statuses, %{ci: ci, failed: failed})
      end)

  @doc "How many times the GitHost Sensor read the statuses of the Card's merge commit (conductor#514)."
  @spec merge_reads(String.t()) :: non_neg_integer()
  def merge_reads(card), do: reads({:merge_statuses, card})

  # The statuses of the Card's merge commit, as `put_merge_commit/4` or `put_merge/4` set them; none for another
  # commit.
  @impl true
  def merge_statuses(card, commit) do
    Agent.get_and_update(__MODULE__, fn cards ->
      key = {:reads, {:merge_statuses, card}}
      cards = Map.update(cards, key, 1, &(&1 + 1))

      case cards[card] do
        _any when is_map_key(cards, {:merge_statuses, commit}) ->
          {{:ok, cards[{:merge_statuses, commit}]}, cards}

        %{pull_request: %{merge_commit: ^commit}, merge_statuses: statuses} ->
          {{:ok, statuses}, cards}

        _other ->
          {{:ok, %{ci: nil, failed: []}}, cards}
      end
    end)
  end

  @doc "The commit statuses that Conductor posted on `commit` of the Card's repo, by Check: the newest result of each."
  @spec posted_statuses(String.t(), String.t()) :: %{String.t() => atom()}
  def posted_statuses(card, commit),
    do: Agent.get(__MODULE__, &Map.get(&1, {:statuses, card, commit}, %{}))

  @doc "A person closes the Card's issue, with no merge (conductor#171)."
  @spec close(String.t()) :: :ok
  def close(card), do: change(card, &%{&1 | state: "closed"})

  @doc "The labels of the Card."
  @spec labels(String.t()) :: [String.t()]
  def labels(card), do: Agent.get(__MODULE__, &Enum.reverse(&1[card].labels))

  @doc """
  The Engineer opens a pull request for the Card, with `head` as its newest commit. CI has not reported yet. `pushed_at`
  is the time the Git host saw the push. "No CI started after" runs from it (conductor#533). nil gives none.
  """
  @spec open_pull_request(String.t(), String.t(), DateTime.t() | nil) :: :ok
  def open_pull_request(card, head, pushed_at \\ nil),
    do:
      change(
        card,
        &%{
          &1
          | pull_request: %{
              number: 1,
              head: head,
              ci: "pending",
              merged: false,
              unlinked: nil,
              pushed_at: pushed_at && DateTime.to_unix(pushed_at)
            }
        }
      )

  @doc "CI passes on the Card's pull request."
  @spec ci_passed(String.t()) :: :ok
  def ci_passed(card), do: change(card, &put_in(&1, [:pull_request, :ci], "success"))

  @doc "The combined CI state of the newest commit of the Card's pull request becomes `ci`, such as nil or `\"pending\"`."
  @spec set_ci(String.t(), String.t() | nil) :: :ok
  def set_ci(card, ci),
    do: change(card, &update_in(&1, [:pull_request], fn pull -> ci(pull, ci) end))

  @doc "CI fails on the newest commit of the Card's pull request."
  @spec ci_failed(String.t()) :: :ok
  def ci_failed(card), do: set_ci(card, "failure")

  # The pull request with the CI result `ci` on its newest commit. A red result also puts the commit in the red
  # commits of the pull request, oldest first, which `pull_request/1` gives as `failed` (conductor#544).
  defp ci(pull, ci) when ci in ~w(failure error) do
    red = Map.get(pull, :red, [])
    %{pull | ci: ci} |> Map.put(:red, if(pull.head in red, do: red, else: red ++ [pull.head]))
  end

  defp ci(pull, ci), do: %{pull | ci: ci}

  @doc "The Engineer pushes `head` as the newest commit of the Card's pull request. CI has not reported on it yet."
  @spec push(String.t(), String.t()) :: :ok
  def push(card, head),
    do:
      change(
        card,
        &update_in(&1, [:pull_request], fn pull -> %{pull | head: head, ci: "pending"} end)
      )

  @doc "How many times the Card's pull request was merged."
  @spec merges(String.t()) :: non_neg_integer()
  def merges(card), do: Agent.get(__MODULE__, &get_in(&1, [card, :merges]))

  @impl true
  def card_link(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    "http://git.test/dendral/#{repo}/issues/#{number}"
  end

  # A Card that the test GitHost does not hold answers an error, as Gitea answers 404, such as a Card of an earlier
  # test that the StateKeeper still keeps.
  @impl true
  def card(card) do
    count_read(:card)

    case Agent.get(__MODULE__, & &1[card]) do
      nil ->
        {:error, :not_found}

      held ->
        {:ok,
         %{
           body: held.body,
           labels: Enum.reverse(held.labels),
           label_ids: Map.new(held.labels, &{&1, [label_id(&1)]}),
           updated_at: nil,
           state: held.state,
           milestone: held.milestone
         }}
    end
  end

  @impl true
  def changed_files(card, _number) do
    Agent.get(__MODULE__, fn state ->
      case state[card][:files_error] do
        nil -> {:ok, state[card][:files] || []}
        reason -> {:error, reason}
      end
    end)
  end

  @doc "The Card's pull request changes the files `files` (conductor#210)."
  @spec set_files(String.t(), [String.t()]) :: :ok
  def set_files(card, files), do: change(card, &Map.put(&1, :files, files))

  # The test GitHost keeps the newest result of each Check on each commit (conductor#54, conductor#514).
  @impl true
  def post_status(card, head, check, result),
    do:
      Agent.update(__MODULE__, fn cards ->
        Map.update(
          cards,
          {:statuses, card, head},
          %{check => result},
          &Map.put(&1, check, result)
        )
      end)

  @impl true
  def add_comment(card, body) do
    case Agent.get_and_update(__MODULE__, &Map.pop(&1, {:comment_error, card})) do
      nil -> change(card, &%{&1 | comments: [body | &1.comments]})
      reason -> {:error, reason}
    end
  end

  @doc "The next comment on `card` answers `{:error, reason}` and writes nothing, as Gitea does when it is down."
  @spec fail_comment_once(String.t(), term()) :: :ok
  def fail_comment_once(card, reason),
    do: Agent.update(__MODULE__, &Map.put(&1, {:comment_error, card}, reason))

  # The text of each comment on the Card, oldest first. Conductor writes every comment on the test GitHost, so each
  # is Conductor's own.
  @impl true
  def comments(card), do: {:ok, Agent.get(__MODULE__, &Enum.reverse(&1[card].comments))}

  @doc """
  A person posts a comment with the text `body` on the Card (`:card`) or on its pull request (`:pull_request`), such as
  the TechLead (conductor#57).
  """
  @spec post_comment(String.t(), String.t(), :card | :pull_request) :: :ok
  def post_comment(card, body, on),
    do:
      change(
        card,
        &%{
          &1
          | posts: [
              %{id: 1_000_000 + System.unique_integer([:positive]), body: body, on: on} | &1.posts
            ]
        }
      )

  # Each comment on the Card, then on its pull request: Conductor's own comments, by their place in the list, and each
  # comment a person posted, oldest first (conductor#57).
  @impl true
  def discussion(card, number) do
    held = Agent.get(__MODULE__, & &1[card])
    own = held.comments |> Enum.reverse() |> Enum.with_index(1)
    posts = Enum.reverse(held.posts)

    {:ok,
     for({body, id} <- own, do: %{id: id, body: body, on: :card}) ++
       for(%{on: :card} = post <- posts, do: post) ++
       for(%{on: :pull_request} = post <- posts, number != nil, do: post)}
  end

  # The diff of the Card's pull request: empty unless a test set one (`set_diff/2`).
  @impl true
  def diff(card, _number), do: {:ok, Agent.get(__MODULE__, &(&1[card][:diff] || ""))}

  @doc "The diff of the Card's pull request becomes `diff`, such as after a push that changes a file (conductor#590)."
  @spec set_diff(String.t(), String.t()) :: :ok
  def set_diff(card, diff), do: change(card, &Map.put(&1, :diff, diff))

  # A Card in no column, or one the test GitHost does not hold, is not on the Board, as the Gitea module answers.
  @impl true
  def column(card) do
    case Agent.get(__MODULE__, &get_in(&1, [card, :column])) do
      nil -> {:error, :not_in_project}
      column -> {:ok, column}
    end
  end

  # As the Gitea Adapter does, an open pull request names the commit of its CI result (`ci_commit`, the head) and the
  # newest master (`base`), so the GitHost Sensor gives its `RequiredChecks` Fact; `CommitMatches` and
  # `RequiredChecksReported` fail closed without them (conductor#408).
  @impl true
  def pull_request(card),
    do: {:ok, Agent.get(__MODULE__, &as_gitea(get_in(&1, [card, :pull_request])))}

  defp as_gitea(%{number: number, head: head} = pull) when is_integer(number),
    do:
      pull
      |> Map.put_new(:ci_commit, head)
      |> Map.put_new(:base, "master-0")
      |> Map.put(:failed, failed(pull))
      |> Map.delete(:red)

  defp as_gitea(pull), do: pull

  # As the Gitea Adapter does (conductor#544): the red commits of the pull request while CI on its newest commit is red,
  # nil otherwise.
  defp failed(%{ci: ci} = pull) when ci in ~w(failure error), do: Map.get(pull, :red, [])
  defp failed(_pull), do: nil

  # The log of each failed CI job of the newest commit of the Card's pull request, as the test set them with
  # put_job_logs/2, while its CI is red (conductor#341); a function that the test set runs instead.
  @impl true
  def failed_job_logs(card, commit) do
    case Agent.get(__MODULE__, &get_in(&1, [card, :pull_request])) do
      %{head: ^commit, ci: ci} when ci in ~w(failure error) ->
        case Agent.get(__MODULE__, &Map.get(&1, {:job_logs, card}, [])) do
          read when is_function(read, 0) -> read.()
          logs -> {:ok, logs}
        end

      _other ->
        {:ok, []}
    end
  end

  @doc """
  The failed CI jobs of the Card's pull request have the logs `logs`, each `%{name: name, log: text}`. A function of
  no arguments in place of `logs` runs at each read, so a test makes the read hang or crash.
  """
  @spec put_job_logs(String.t(), [map()] | (-> term())) :: :ok
  def put_job_logs(card, logs),
    do: Agent.update(__MODULE__, &Map.put(&1, {:job_logs, card}, logs))

  @impl true
  def merge(card, head) do
    Agent.get_and_update(__MODULE__, fn cards ->
      case cards[card].pull_request do
        %{head: ^head, merged: false} ->
          merged = %{cards[card] | merges: cards[card].merges + 1, state: "closed"}
          {:ok, Map.put(cards, card, put_in(merged, [:pull_request, :merged], true))}

        # The merge is done, as Gitea's Adapter answers (conductor#307).
        %{merged: true} ->
          {:ok, cards}

        nil ->
          {{:error, {:no_pull_request, card}}, cards}

        _other ->
          {{:error, :not_mergeable}, cards}
      end
    end)
  end

  # The test GitHost holds no master, so no pull request of it is behind master (conductor#49), and it updates nothing.
  # A merged pull request needs no update, and a Card with none has nothing to update, as Gitea's Adapter answers
  # (conductor#307).
  @impl true
  def update_branch(card) do
    case Agent.get(__MODULE__, &get_in(&1, [card, :pull_request])) do
      %{merged: true} -> :ok
      nil -> {:error, {:no_pull_request, card}}
      _open -> {:error, :no_master}
    end
  end

  # A read of the columns waits first when the test made the GitHost slow, and answers an error when the test made it
  # fail (conductor#205). The wait runs in the caller, so a Poller that stops the read stops the wait.
  @impl true
  def cards_in(column) do
    case Agent.get(__MODULE__, &{Map.get(&1, :cards_in_wait), Map.get(&1, :cards_in_error)}) do
      {_wait, reason} when reason != nil ->
        {:error, reason}

      {wait, nil} ->
        if wait, do: Process.sleep(wait)
        {:ok, Agent.get(__MODULE__, &in_order(&1, column))}
    end
  end

  # The Cards of `column`: those that the Owner's order names, in its order, then the others by name (conductor#203).
  defp in_order(cards, column) do
    in_column = Enum.sort(for {card, %{column: ^column}} <- cards, do: card)
    order = Enum.filter(Map.get(cards, {:order, column}, []), &(&1 in in_column))
    order ++ (in_column -- order)
  end

  @doc """
  The Owner drags the Cards of `column` into `order`, the top Card first (conductor#203). With no order, a column lists
  its Cards by name.
  """
  @spec set_order(String.t(), [String.t()]) :: :ok
  def set_order(column, order),
    do: Agent.update(__MODULE__, &Map.put(&1, {:order, column}, order))

  @doc "Each later read of a column waits `ms` milliseconds first, as a slow Gitea does."
  @spec slow_cards_in(non_neg_integer()) :: :ok
  def slow_cards_in(ms), do: Agent.update(__MODULE__, &Map.put(&1, :cards_in_wait, ms))

  @doc "Each later read of a column answers `{:error, reason}`, as Gitea answers when it is down."
  @spec fail_cards_in(term()) :: :ok
  def fail_cards_in(reason), do: Agent.update(__MODULE__, &Map.put(&1, :cards_in_error, reason))

  @doc "The id of the label `name`, as the test GitHost gives it: the same for each Card."
  @spec label_id(String.t()) :: pos_integer()
  def label_id(name), do: :erlang.phash2(name) + 1

  @impl true
  def add_label(card, label),
    do: change(card, &%{&1 | labels: Enum.uniq([label | &1.labels])})

  @impl true
  def remove_label(card, label),
    do: change(card, &%{&1 | labels: List.delete(&1.labels, label)})

  # The roadmap graph (conductor#73): the feature test of conductor#73 runs on the Gitea twin, so the test GitHost holds
  # no dependencies and no files, and writes nothing. The open Cards of a milestone that a test made
  # (`add_milestone/4`), each its own title (conductor#465); none for any other milestone.
  @impl true
  def open_cards(repo, title) do
    Agent.get(__MODULE__, fn state ->
      held = held_milestone(Map.get(state, :milestones, %{}), repo, title)
      {:ok, if(held, do: cards_of(state, repo, held.id), else: [])}
    end)
  end

  defp cards_of(state, repo, id),
    do:
      for(
        {card, %{milestone: ^id, state: "open"}} <- state,
        is_binary(card),
        repo(card) == repo,
        do: %{card: card, title: card}
      )

  # Every Card of each milestone titled `title` that a test made (`add_milestone/4`, `name_milestone/3`), in any repo,
  # open and closed, each its own title (conductor#476, conductor#483); none for any other title. Each read counts
  # (`reads(:milestone_cards)`).
  @impl true
  def milestone_cards(title) do
    count_read(:milestone_cards)

    Agent.get(__MODULE__, fn state ->
      held =
        for {{repo, id}, %{title: ^title}} <- Map.get(state, :milestones, %{}),
            into: MapSet.new(),
            do: {repo, id}

      {:ok,
       for(
         {card, %{milestone: id, state: card_state}} <- state,
         is_binary(card),
         MapSet.member?(held, {repo(card), id}),
         do: %{card: card, title: card, open: card_state == "open"}
       )}
    end)
  end

  # The open Cards of `column` (conductor#465): each Card is its own title, with the title of its milestone.
  @impl true
  def open_cards_in(column) do
    Agent.get(__MODULE__, fn state ->
      held = Map.get(state, :milestones, %{})

      {:ok,
       for {card, %{column: ^column, state: "open"} = facts} <- state, is_binary(card) do
         %{card: card, title: card, milestone: title_of(held, card, facts.milestone)}
       end}
    end)
  end

  defp title_of(_held, _card, nil), do: nil
  defp title_of(held, card, id), do: held[{repo(card), id}].title

  defp repo(card), do: card |> String.split("#") |> hd()

  @doc """
  How many times the GitHost Adapter read `kind`: `:blockers`, one dependency list of a Card, `:card`, the text of one
  Card (conductor#526), `:milestone`, one milestone (conductor#465), or `:milestone_cards`, one list of every Card of a
  milestone (conductor#476). Each read counts once.
  """
  @spec reads(:blockers | :card | :milestone | :milestone_cards) :: non_neg_integer()
  def reads(kind), do: Agent.get(__MODULE__, &Map.get(&1, {:reads, kind}, 0))

  defp count_read(kind),
    do: Agent.update(__MODULE__, &Map.update(&1, {:reads, kind}, 1, fn n -> n + 1 end))

  # A milestone that a test made (`add_milestone/3`) answers as it is, by its id or its title; a read of milestones
  # fails when a test made it fail (`fail_milestones/1`). Any other milestone is a plain open milestone with no Card,
  # as the roadmap Sensor reads it (conductor#302).
  @impl true
  def milestone(repo, title) do
    count_read(:milestone)

    Agent.get(__MODULE__, fn state ->
      held = Map.get(state, :milestones, %{})

      case {Map.get(state, :milestone_error), held_milestone(held, repo, title)} do
        {nil, nil} -> {:ok, plain_milestone(repo, title)}
        {nil, milestone} -> {:ok, counted(milestone, state, repo)}
        {reason, _milestone} -> {:error, reason}
      end
    end)
  end

  defp held_milestone(held, repo, title),
    do:
      Enum.find_value(held, fn
        {{^repo, id}, m} -> if "#{id}" == title or m.title == title, do: m
        {_other_repo, _m} -> nil
      end)

  # A milestone that a test made counts its open and its closed Cards, as Gitea counts them.
  defp counted(milestone, state, repo) do
    held =
      for {card, %{milestone: id, state: card_state}} <- state,
          is_binary(card),
          id == milestone.id,
          repo(card) == repo,
          do: card_state

    %{
      milestone
      | open: Enum.count(held, &(&1 == "open")),
        closed: Enum.count(held, &(&1 == "closed"))
    }
  end

  defp plain_milestone(repo, title),
    do: %{
      id: 0,
      title: title,
      description: "",
      state: "open",
      url: milestone_url(repo, 0),
      open: 0,
      closed: 0,
      closed_at: nil
    }

  # The page of a milestone in Gitea, a link to another site as the real adapter gives it: the pages of Conductor
  # link it, so a path of Conductor would be a link that loads no page (conductor#485).
  defp milestone_url(repo, id), do: "http://git.test/dendral/#{repo}/milestone/#{id}"

  @doc """
  The TechLead makes the open milestone `id` of `repo`, with `description`, and puts each Card of `cards` in it
  (conductor#425).
  """
  @spec add_milestone(String.t(), pos_integer(), String.t(), [String.t()]) :: :ok
  def add_milestone(repo, id, description, cards \\ []) do
    milestone = %{
      plain_milestone(repo, "Milestone #{id}")
      | id: id,
        description: description,
        url: milestone_url(repo, id)
    }

    Agent.update(
      __MODULE__,
      &Map.update(&1, :milestones, %{{repo, id} => milestone}, fn held ->
        Map.put(held, {repo, id}, milestone)
      end)
    )

    Enum.each(cards, &put_milestone(&1, id))
  end

  @doc "The TechLead names the milestone `id` of `repo` `title`, as the Owner sees it in Gitea (conductor#465)."
  @spec name_milestone(String.t(), pos_integer(), String.t()) :: :ok
  def name_milestone(repo, id, title),
    do: Agent.update(__MODULE__, &put_in(&1, [:milestones, {repo, id}, :title], title))

  @doc "The TechLead puts the Card in the milestone with the id `id`, or takes it out of its milestone for nil."
  @spec put_milestone(String.t(), pos_integer() | nil) :: :ok
  def put_milestone(card, id), do: change(card, &%{&1 | milestone: id})

  @doc "Each later read of a milestone answers `{:error, reason}`, as Gitea answers when it cannot give it."
  @spec fail_milestones(term()) :: :ok
  def fail_milestones(reason),
    do: Agent.update(__MODULE__, &Map.put(&1, :milestone_error, reason))

  # Each milestone that a test made (`add_milestone/4`), open and closed, by its repo and its id, with its count and
  # its close (conductor#485, conductor#499); a read fails when a test made the reads of milestones fail
  # (`fail_milestones/1`).
  @impl true
  def milestones do
    Agent.get(__MODULE__, fn state ->
      case Map.get(state, :milestone_error) do
        nil ->
          {:ok,
           for(
             {{repo, _id}, m} <- Enum.sort(Map.get(state, :milestones, %{})),
             counted = counted(m, state, repo),
             do:
               counted
               |> Map.take([:id, :title, :url, :open, :closed, :state, :closed_at])
               |> Map.put(:repo, repo)
           )}

        reason ->
          {:error, reason}
      end
    end)
  end

  # The close of a milestone that the test GitHost does not hold answers an error, as Gitea answers 404. The test
  # GitHost reads no clock: each close stamps the next second after 2026-12-01 (conductor#499).
  @impl true
  def close_milestone(repo, id) do
    Agent.get_and_update(__MODULE__, fn state ->
      case get_in(state, [Access.key(:milestones, %{}), {repo, id}]) do
        nil ->
          {{:error, :not_found}, state}

        _held ->
          closes = Map.get(state, :closes, 0) + 1
          at = DateTime.add(~U[2026-12-01 00:00:00Z], closes)
          {:ok, state |> Map.put(:closes, closes) |> closed(repo, id, at)}
      end
    end)
  end

  @doc """
  The Owner closes the milestone `id` of `repo` at `at`, as Gitea stamps the time of a close (conductor#499). An `at` of
  nil or a text gives a closed milestone with that close, as Gitea gives it, so a test can give a close that is no time.
  """
  @spec close_milestone_at(String.t(), pos_integer(), DateTime.t() | String.t() | nil) :: :ok
  def close_milestone_at(repo, id, at), do: Agent.update(__MODULE__, &closed(&1, repo, id, at))

  defp closed(state, repo, id, at),
    do:
      update_in(
        state,
        [:milestones, {repo, id}],
        &Map.merge(&1, %{state: "closed", closed_at: close_text(at)})
      )

  defp close_text(%DateTime{} = at), do: DateTime.to_iso8601(at)
  defp close_text(text), do: text

  # A commit of the test GitHost holds no file (conductor#198), unless a test puts files in it (conductor#300). A
  # failed read of files (`fail_files/1`) fails the archive too.
  @impl true
  def archive(repo, ref) do
    Agent.get(__MODULE__, fn state ->
      case Map.get(state, :file_error) do
        nil -> {:ok, state |> Map.get(:archives, %{}) |> Map.get({repo, ref}, [])}
        reason -> {:error, reason}
      end
    end)
  end

  @doc "The archive of `ref` of `repo` holds `files`, each `{path, text}` (conductor#300)."
  @spec put_archive(String.t(), String.t(), [{String.t(), String.t()}]) :: :ok
  def put_archive(repo, ref, files),
    do: Agent.update(__MODULE__, &put_in(&1, [Access.key(:archives, %{}), {repo, ref}], files))

  # The test GitHost holds only the blockers that `link_blocker/2` wrote (conductor#338): the feature tests of
  # conductor#122 and conductor#338 run on the Gitea twin. A blocker is open unless a test closed its Card, and names
  # the title of its milestone (conductor#476).
  @impl true
  def blockers(card) do
    count_read(:blockers)

    Agent.get(__MODULE__, fn state ->
      held = Map.get(state, :milestones, %{})

      {:ok,
       for blocker <- Map.get(state, {:blockers, card}, []) do
         facts = state[blocker] || %{state: "open", milestone: nil}

         %{
           card: blocker,
           title: blocker,
           open: facts.state == "open",
           milestone: title_of(held, blocker, facts.milestone)
         }
       end}
    end)
  end

  @impl true
  def link_blocker(card, blocker),
    do:
      Agent.update(
        __MODULE__,
        &Map.update(&1, {:blockers, card}, [blocker], fn linked ->
          Enum.uniq(linked ++ [blocker])
        end)
      )

  @impl true
  def unlink_blocker(card, blocker),
    do:
      Agent.update(
        __MODULE__,
        &Map.update(&1, {:blockers, card}, [], fn linked -> List.delete(linked, blocker) end)
      )

  @impl true
  def column_since(card) do
    case column(card) do
      {:ok, column} -> {:ok, %{column: column, since: nil}}
      {:error, :not_in_project} -> {:ok, %{column: nil, since: nil}}
    end
  end

  # The merges that the test put from `since` on, with the time of each as Gitea writes it (conductor#581). A merge
  # updates its pull request, so Gitea's search of the pull requests updated since `since` finds each one.
  @impl true
  def merged_since(since) do
    {:ok, since, _offset} = DateTime.from_iso8601(since)

    merges =
      for merge <- Agent.get(__MODULE__, &Map.get(&1, :merges, [])),
          DateTime.compare(merge.merged_at, since) != :lt,
          do: %{merge | merged_at: DateTime.to_iso8601(merge.merged_at)}

    {:ok, merges}
  end

  @doc """
  Gitea merged the pull request of `card` at `merged_at`, with the merge commit `commit` on master, whose statuses give
  the combined state `ci` (conductor#581). The Card need not be on the test Board: the merge may be of any repo.
  """
  @spec put_merge(String.t(), DateTime.t(), String.t(), String.t() | nil) :: :ok
  def put_merge(card, merged_at, commit, ci),
    do:
      Agent.update(__MODULE__, fn state ->
        merge = %{card: card, merged_at: merged_at, merge_commit: commit}

        state
        |> Map.update(:merges, [merge], &(&1 ++ [merge]))
        |> Map.put({:merge_statuses, commit}, %{ci: ci, failed: []})
      end)

  # A repo of the test GitHost has no CI files, so it requires no check (conductor#122).
  @impl true
  def required_checks(_repo, _ref, _files), do: {:ok, []}

  @impl true
  def file(repo, _branch, path) do
    Agent.get(__MODULE__, fn state ->
      case Map.get(state, :file_error) do
        nil ->
          {:ok, %{text: state |> Map.get(:files, %{}) |> Map.get({repo, path}, ""), commit: nil}}

        reason ->
          {:error, reason}
      end
    end)
  end

  @doc "Each later read of the file `path` of `repo`, on any branch, gives `text`; any other file reads empty."
  @spec put_file(String.t(), String.t(), String.t()) :: :ok
  def put_file(repo, path, text),
    do:
      Agent.update(
        __MODULE__,
        &Map.update(&1, :files, %{{repo, path} => text}, fn files ->
          Map.put(files, {repo, path}, text)
        end)
      )

  @doc "Each later read of a file answers `{:error, reason}`, as Gitea answers when it cannot give the file."
  @spec fail_files(term()) :: :ok
  def fail_files(reason), do: Agent.update(__MODULE__, &Map.put(&1, :file_error, reason))

  @impl true
  def write_file(_repo, _branch, _path, _text, _message), do: :ok

  # A change of a Card that the test GitHost does not hold answers an error, as Gitea answers 404.
  defp change(card, fun) do
    Agent.get_and_update(__MODULE__, fn cards ->
      if Map.has_key?(cards, card),
        do: {:ok, Map.update!(cards, card, fun)},
        else: {{:error, :not_found}, cards}
    end)
  end
end
