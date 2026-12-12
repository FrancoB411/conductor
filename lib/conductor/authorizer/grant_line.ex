defmodule Conductor.Authorizer.GrantLine do
  @moduledoc """
  Reads the Owner's line of plain words into the fields of a grant or a withdraw (guides/architecture/tool-policy.md,
  section 4). The words follow fixed forms, so no AI reads them (docs/decisions/0020-tool-policy.md, Alternatives):

  - `<who> may <what>[ once | twice | <n> times]`, for example "the tech lead may push the vault to master once". The
    words of `<what>` name one deny rule (`Conductor.Authorizer.ToolPolicy`, the `grant` words of each rule), and a
    Card when they hold `<repo>#<n>`. The count is 1 when the line names none.
  - `remove Irreversible from <repo>#<n>`: the TechLead may remove the label Irreversible from that Card once.
  - `move <repo>#<n>[, <repo>#<n> ...][ and <repo>#<n>] into Build`: the TechLead may move each Card into Build once,
    with the Command `move_into_build` (conductor#325). The line makes one grant for each Card.
  - `set <setting> to <value>`: the TechLead may save that one runtime Setting with that one whole number once, with
    the Command `set_setting` (conductor#336). The line does not check the name or the range: the Command checks both
    at the save, as it does for the Owner (`Conductor.Core.EngineerLimit.check/2`).
  - `withdraw the grants of <who>`: every live grant of that Account ends.
  - `yes`, `go` or `do it`, alone on the line (conductor#447): the TechLead may move each Card of the open offer into
    Build once. The TechLead made the offer with the Command `offer_move`; the caller hands it in, so the line grants
    only what the TechLead registered, never what a model reads into the chat. With no open offer, it grants nothing.
  - `build <card>[, <card> ...][ and <card>]`, or `start` in place of `build` (conductor#447): as the `move` form. A
    `<card>` is `<repo>#<n>`, or a bare `<n>` when exactly one Card that the caller hands in has that number. After the
    Cards, more words may follow only a comma or a full stop, so "build 446 failed again" grants nothing.

  `<who>` is "the tech lead" or "the engineer of <repo>#<n>". Case does not count, and a full stop may end the line.
  The line starts with the grant. After the `remove Irreversible`, the `move` and the `set` forms, more words may follow
  a comma, a full stop or a space, and they do not count: "move conductor#81 into Build, next" grants the move
  (conductor#349).
  """

  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope

  @typedoc """
  The fields of one grant: the Account, the name of the deny rule it lifts, its Card or nil, its count of uses. A grant
  of `set_setting` also names its Setting and its value.
  """
  @type grant :: %{
          required(:account) => String.t(),
          required(:rule) => String.t(),
          required(:card) => String.t() | nil,
          required(:count) => pos_integer(),
          optional(:setting) => String.t(),
          optional(:value) => non_neg_integer()
        }

  @type result ::
          {:grant, grant()}
          | {:grants, [grant(), ...]}
          | {:withdraw, String.t()}
          | {:error, String.t()}

  @typedoc """
  What the caller knows when it reads a line: the Cards of the TechLead's open offer, or nil when none is open; and the
  Cards that Conductor holds, by which a bare number names one Card.
  """
  @type context :: %{offer: [String.t()] | nil, cards: [String.t()]}

  @card ~r/\b([\w.-]+#\d+)\b/
  # A Card of the short form: `<repo>#<n>` or a bare `<n>`.
  @short "(?:[\\w.-]+#)?\\d+"
  @cards ~r/\A[\w.-]+#\d+(?:\s*,\s*[\w.-]+#\d+)*(?:,?\s+and\s+[\w.-]+#\d+)?\z/i
  @counts %{"once" => 1, "twice" => 2}

  # The words after a grant that ends at a fixed word: a comma, a full stop or a space, then any words, which do not
  # count (conductor#349). A grant in the middle of a line still grants nothing, as each form starts at `\A`.
  @rest "(?:[\\s,.].*)?"

  # Each fixed form of the line, in the order that `read/2` tries them, with the function that reads its parts. The
  # `grant` form keeps `\z`: its `<what>` is free text, so no word marks the end of its grant.
  @forms [
    yes: ~r/\A(?:yes|go|do\s+it)[.!]?\z/i,
    short:
      ~r/\A(?:build|start)\s+(#{@short}(?:\s*,\s*#{@short})*(?:,?\s+and\s+#{@short})?)(?:[,.].*)?\z/is,
    irreversible: ~r/\Aremove\s+Irreversible\s+from\s+([\w.-]+#\d+)#{@rest}\z/is,
    moves: ~r/\Amove\s+(.+?)\s+into\s+Build#{@rest}\z/is,
    # The value takes a whole number with its decimals first, so "set ... to 2.5" reads 2.5, and refuses it, not 2.
    setting: ~r/\Aset\s+([a-z_]+)\s+to\s+(-?\d+(?:\.\d+)?|\S+?)#{@rest}\z/is,
    withdraw: ~r/\Awithdraw\s+(?:every|all|the)?\s*grants?\s+of\s+(.+)\z/i,
    grant: ~r/\A(.+?)\s+may\s+(.+?)(?:\s+(once|twice|\d+\s+times))?\z/i
  ]

  @no_grant ~s(the line names no grant: write "<who> may <what> once", "remove Irreversible from <repo>#<n>", ) <>
              ~s("move <repo>#<n> into Build", "build <n>", "set <setting> to <value>" or ) <>
              ~s("withdraw the grants of <who>")

  @doc """
  The grant or the withdraw that `line` names, or why it names neither. `context` holds the open offer and the Cards
  that Conductor holds; with none, "yes" and a bare number grant nothing.
  """
  @spec read(String.t(), context()) :: result()
  def read(line, context \\ %{offer: nil, cards: []}) do
    words = line |> String.trim() |> String.trim_trailing(".")

    case Enum.find_value(@forms, fn {form, regex} -> parts(form, Regex.run(regex, words)) end) do
      {:yes, _parts} -> yes(context.offer)
      {:short, [_words, cards]} -> short(cards, context.cards)
      {form, parts} -> form(form, parts)
      nil -> {:error, @no_grant}
    end
  end

  # The Cards of an offer: one or more `<repo>#<n>`, split by commas, spaces or "and".
  @offer ~r/\A[\w.-]+#\d+(?:(?:\s*,\s*|\s+)(?:and\s+)?[\w.-]+#\d+)*\z/i

  @doc """
  The Cards that `cards` names, the text of the TechLead's Command `offer_move` (conductor#447): one or more
  `<repo>#<n>`, split by commas, spaces or "and", each once. Any other text names no Cards.
  """
  @spec offer(term()) :: {:ok, [String.t(), ...]} | {:error, :no_cards}
  def offer(cards) when is_binary(cards) do
    cards = String.trim(cards)

    if Regex.match?(@offer, cards),
      do: {:ok, for([_card, card] <- Regex.scan(@card, cards), uniq: true, do: card)},
      else: {:error, :no_cards}
  end

  def offer(_cards), do: {:error, :no_cards}

  defp parts(_form, nil), do: nil
  defp parts(form, parts), do: {form, parts}

  defp form(:irreversible, [_words, card]),
    do:
      {:grant,
       %{account: Scope.tech_lead_account(), rule: "remove_irreversible", card: card, count: 1}}

  defp form(:moves, [_words, cards]), do: moves(cards)

  defp form(:setting, [_words, setting, value]) do
    case Integer.parse(value) do
      {value, ""} when value >= 0 ->
        {:grant,
         %{
           account: Scope.tech_lead_account(),
           rule: "set_setting",
           card: nil,
           count: 1,
           setting: String.downcase(setting),
           value: value
         }}

      _other ->
        {:error,
         "\"#{value}\" is no whole number: write \"set <setting> to <value>\", such as \"set max_running_cards to 3\""}
    end
  end

  defp form(:withdraw, [_words, who]) do
    with {:ok, account} <- account(who), do: {:withdraw, account}
  end

  defp form(:grant, parts), do: grant(parts)

  # "yes" grants the move of each Card of the open offer, which the TechLead registered with `offer_move`.
  defp yes(offer) when is_list(offer) and offer != [],
    do: {:grants, Enum.map(Enum.uniq(offer), &move/1)}

  defp yes(_none),
    do:
      {:error,
       ~s(no move is offered, so "yes" grants nothing: write "build <n>" or "move <repo>#<n> into Build")}

  # "build 446 and conductor#447": each bare number names the one Card of `held` with that number.
  defp short(words, held) do
    names = Regex.scan(~r/[\w.-]+#\d+|\d+/, words) |> List.flatten() |> Enum.uniq()

    case Enum.reduce_while(names, [], &resolve(&1, held, &2)) do
      {:error, _why} = error -> error
      cards -> {:grants, cards |> Enum.reverse() |> Enum.uniq() |> Enum.map(&move/1)}
    end
  end

  defp resolve(name, held, cards) do
    if String.contains?(name, "#") do
      {:cont, [name | cards]}
    else
      case Enum.filter(held, &String.ends_with?(&1, "#" <> name)) do
        [card] ->
          {:cont, [card | cards]}

        [] ->
          {:halt, {:error, "Conductor holds no Card ##{name}: write \"build <repo>##{name}\""}}

        many ->
          {:halt,
           {:error,
            "##{name} names a Card in more than one repo (#{Enum.join(Enum.sort(many), ", ")}): " <>
              "write \"build <repo>##{name}\""}}
      end
    end
  end

  defp move(card),
    do: %{account: Scope.tech_lead_account(), rule: "move_into_build", card: card, count: 1}

  # One grant of the TechLead for each Card of `cards`, which the line names once each.
  defp moves(cards) do
    if Regex.match?(@cards, cards) do
      grants = for [_card, card] <- Regex.scan(@card, cards), uniq: true, do: move(card)

      {:grants, grants}
    else
      {:error,
       "\"#{cards}\" names no Cards: write \"move <repo>#<n>[, <repo>#<n>][ and <repo>#<n>] into Build\""}
    end
  end

  defp grant([_words, who, what | count]) do
    with {:ok, account} <- account(who),
         {:ok, rule} <- rule(what),
         {:ok, count} <- count(count) do
      {:grant, %{account: account, rule: rule, card: card(what), count: count}}
    end
  end

  defp account(who) do
    who = who |> String.trim() |> String.downcase()

    # Enum.member?/2, not `in` a literal list: `cover` cannot compile that form in a `cond`, and the coverage run of CI
    # fails.
    cond do
      Enum.member?(["the tech lead", "the techlead", "tech lead"], who) ->
        {:ok, Scope.tech_lead_account()}

      parts = Regex.run(~r/\A(?:the\s+)?engineer\s+of\s+([\w.-]+#\d+)\z/, who) ->
        {:ok, Scope.for_engineer(List.last(parts)).account}

      true ->
        {:error,
         "\"#{who}\" names no Account: write \"the tech lead\" or \"the engineer of <repo>#<n>\""}
    end
  end

  defp rule(what) do
    case ToolPolicy.granted_by(what) do
      nil -> {:error, "\"#{what}\" names no deny rule that a grant lifts"}
      rule -> {:ok, Atom.to_string(rule.id)}
    end
  end

  defp count([]), do: {:ok, 1}

  defp count([word]) do
    word = String.downcase(word)

    case Map.fetch(@counts, word) do
      {:ok, count} -> {:ok, count}
      :error -> times(Integer.parse(word))
    end
  end

  defp times({count, _times}) when count > 0, do: {:ok, count}
  defp times(_other), do: {:error, "a grant needs a count of 1 or more"}

  defp card(what) do
    case Regex.run(@card, what) do
      [_card, card] -> card
      nil -> nil
    end
  end
end
