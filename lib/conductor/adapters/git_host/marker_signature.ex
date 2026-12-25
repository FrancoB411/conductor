defmodule Conductor.Adapters.GitHost.MarkerSignature do
  @moduledoc """
  Signs each marker comment that becomes a Fact, and checks the signature when Conductor reads it back (conductor#760;
  guides/architecture/card-lifecycle.md, section 5). Conductor, the TechLead and the Engineers write with one account of
  the Git host, so the account of a comment proves nothing about its writer. The signature does.

  Only the GitHost calls it: `GitHost.add_marker/2` signs each marker, and `GitHost.markers/1` reads them back.

  The signature is the last line of the comment, `<!-- signature=<token> -->`, a `Phoenix.Token` of `Conductor.Tokens`.
  It covers the Card and the whole text before it: the kind of the marker, each of its fields, and the rows of a review.
  So a copy on another Card, an edit and an added line all break it. The marker itself stays as it was, so the version
  before conductor#760 still reads it after a RollBack.

  A marker counts for nothing when its signature is missing or wrong, and when it is a second copy of a signed comment
  of the same Card. `read/3` names each such comment for the TechLead's to-do list.

  **Old comments:** the version before conductor#760 signed nothing. A marker with no signature counts when Conductor's
  account wrote it and its last write is before `signed_from` (config). An old merge approval never counts: it opens
  the merge of an Irreversible Card, so the Owner writes the line again. `old?/1` holds the rule and its shortcut tag.

  **Bound:** one signature for each marker, under 200 bytes.
  """

  alias Conductor.Tokens

  # The markers that become a Fact: the approvals and the changed inputs, the code review and the shortcut search.
  @marker ~r/<!-- (approved-input-changed|code-review|shortcuts) \w+=/
  @merge "<!-- approved-input-changed input=merge "
  @signed ~r/\A(.*)\n\n<!-- signature=(\S+) -->\s*\z/s

  @typedoc """
  The markers of a Card: the text of each comment with a marker that counts, oldest first, and the id of each comment
  with a marker that counts for nothing.
  """
  @type markers :: %{texts: [String.t()], unsigned: [pos_integer()]}

  @typedoc "One comment on the Card, as `t:Conductor.Adapters.GitHost.comment/0` gives it."
  @type comment :: %{
          required(:id) => pos_integer(),
          required(:body) => String.t() | nil,
          optional(:written_at) => String.t(),
          optional(atom()) => term()
        }

  @doc "The marker comment `text` of `card` with its signature as the last line."
  @spec sign(String.t(), String.t()) :: String.t()
  def sign(card, text) do
    text = String.trim_trailing(text)
    text <> "\n\n<!-- signature=" <> Tokens.marker(digest(card, text)) <> " -->"
  end

  # shortcut: [sc-760a1c3e] a marker with no signature counts when it is older than `signed_from`, so the open Cards
  # keep the approvals and the reviews of the version before conductor#760. A session can forge one until that time; the
  # upgrade path is the Contract Card that deletes this rule once no open Card holds such a comment, conductor#769
  @doc "True for a comment with a marker and no signature line that the version before conductor#760 could write."
  @spec old?(comment()) :: boolean()
  def old?(%{written_at: at} = comment),
    do: marked?(comment) and unsigned?(comment) and before?(at)

  def old?(_comment), do: false

  defp marked?(%{body: body}), do: is_binary(body) and body =~ @marker

  defp unsigned?(%{body: body}),
    do: not (body =~ @signed) and not String.contains?(body, @merge)

  defp before?(at) do
    {:ok, at, _offset} = DateTime.from_iso8601(at)
    DateTime.before?(at, Application.fetch_env!(:conductor, __MODULE__)[:signed_from])
  end

  @doc """
  The markers of `card` in `comments`, all the comments on it, oldest first. `own` holds the texts of the comments of
  Conductor's own account: only they can be old comments.
  """
  @spec read(String.t(), [comment()], [String.t()]) :: markers()
  def read(card, comments, own) do
    marked = Enum.filter(comments, &marked?/1)
    counted = marked |> Enum.uniq_by(& &1.body) |> Enum.filter(&counts?(card, &1, own))

    %{texts: Enum.map(counted, & &1.body), unsigned: Enum.map(marked -- counted, & &1.id)}
  end

  defp counts?(card, %{body: body} = comment, own),
    do: signed?(card, body) or (old?(comment) and body in own)

  defp signed?(card, body) do
    case Regex.run(@signed, body) do
      [_whole, text, token] -> Tokens.marker?(token, digest(card, text))
      nil -> false
    end
  end

  # The Git host may give a line end in another form than the one that Conductor sent.
  defp digest(card, text),
    do: :crypto.hash(:sha256, [card, "\n", String.replace(text, "\r\n", "\n")])
end
