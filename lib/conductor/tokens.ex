defmodule Conductor.Tokens do
  @moduledoc """
  Signs and checks the Engineer token and the TechLead token (guides/architecture/security-and-policy.md, section 3;
  docs/decisions/0029-api-and-authenticator.md).

  Conductor signs each token with `Phoenix.Token`, with a secret that the application makes at each start of Conductor
  (`new_secret/0`) and keeps only in memory. No file holds it, so a token signed before a restart of Conductor fails
  after it. The two kinds have their own salt, so a token checks only as its own kind. An Engineer token names one
  Card. No token ends on a clock: the Authenticator refuses an Engineer token when its Card is not in Build or Review.

  Conductor writes each token to a file of its token folder (config `folder`), mode 600 in a folder of mode 700:
  `write_engineer/1` at each start of an Engineer (the ClaudeCode Adapter calls it), to `<repo>-<n>`, and
  `write_tech_lead/0` at each start of Conductor, to `tech-lead`, which the TechLead's session reads. The Owner's Query
  `tech_lead_token` also signs a TechLead token. The Authenticator checks each token. The Tokens are their own
  top-level boundary, so each of them may call it.
  """

  # shortcut: the secret is safe only from processes of other Linux users; every Engineer and the TechLead run as the
  # Linux user of Conductor, so each can read every token file, and can type `Conductor.Tokens.tech_lead()` into the
  # iex shell of the tmux session `conductor`, where Conductor runs, and read the token; conductor#107 gives each
  # Engineer its own Linux user.

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    exports: []

  @engineer "conductor engineer token"
  @tech_lead "conductor tech lead token"
  @tech_lead_account "dendral-tech-lead"

  @doc """
  Makes a new random secret for the tokens, in memory only. The application calls it once at each start, before any
  process signs or checks a token; each token of the secret before it fails from then on.
  """
  @spec new_secret() :: :ok
  def new_secret, do: :persistent_term.put(__MODULE__, :crypto.strong_rand_bytes(64))

  @doc "Writes a new Engineer token of `card` (`<repo>#<n>`) to the file `<repo>-<n>` of the token folder."
  @spec write_engineer(String.t()) :: :ok | {:error, File.posix()}
  def write_engineer(card), do: write(String.replace(card, "#", "-"), engineer(card))

  @doc "Writes a new TechLead token to the file `tech-lead` of the token folder, for the TechLead's session."
  @spec write_tech_lead() :: :ok | {:error, File.posix()}
  def write_tech_lead, do: write("tech-lead", tech_lead())

  # A new Engineer token for `card` (`<repo>#<n>`).
  defp engineer(card), do: Phoenix.Token.sign(secret(), @engineer, card)

  @doc "A new TechLead token."
  @spec tech_lead() :: String.t()
  def tech_lead, do: Phoenix.Token.sign(secret(), @tech_lead, @tech_lead_account)

  @doc """
  What `token` proves: `{:engineer, card}`, `{:tech_lead, account}`, or `{:error, :invalid}` for a token that no key
  of Conductor signed.
  """
  @spec verify(String.t()) ::
          {:ok, {:engineer, String.t()} | {:tech_lead, String.t()}} | {:error, :invalid}
  def verify(token) do
    Enum.find_value([engineer: @engineer, tech_lead: @tech_lead], {:error, :invalid}, fn {kind,
                                                                                          salt} ->
      case Phoenix.Token.verify(secret(), salt, token, max_age: :infinity) do
        {:ok, data} -> {:ok, {kind, data}}
        {:error, _why} -> nil
      end
    end)
  end

  defp secret, do: :persistent_term.get(__MODULE__)

  # The file `name` of the token folder holds `token`. The file is empty and mode 600 before the token goes in.
  # The path is the token folder of config and a Card's repo and number, or `tech-lead`, never other text of a request.
  # sobelow_skip ["Traversal.FileModule"]
  defp write(name, token) do
    folder = Application.fetch_env!(:conductor, __MODULE__)[:folder]
    file = Path.join(folder, name)

    with :ok <- File.mkdir_p(folder),
         :ok <- File.chmod(folder, 0o700),
         :ok <- File.write(file, ""),
         :ok <- File.chmod(file, 0o600),
         do: File.write(file, token)
  end
end
