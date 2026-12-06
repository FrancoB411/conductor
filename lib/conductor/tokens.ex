defmodule Conductor.Tokens do
  @moduledoc """
  Signs and checks the Engineer token and the TechLead token (guides/architecture/security-and-policy.md, section 3;
  docs/decisions/0029-api-and-authenticator.md).

  Conductor signs each token with `Phoenix.Token`, with a secret that it keeps only in memory (`start_secret/0`). No
  file holds it. A start by hand makes a new secret, so a token signed before it fails after it. A Deploy keeps the
  secret: the copy that works hands its secret to the standby in the standby's environment (`hand_over_env/0`), so a
  token signed before a Deploy works after it. The two kinds have their own salt, so a token checks only as its own kind. An Engineer token names one
  Card. No token ends on a clock: the Authenticator refuses an Engineer token when its Card is not in Build or Review.

  `write_tech_lead/0` writes the TechLead token at each start of Conductor to the file `tech-lead` of its token folder
  (config `folder`), mode 600 in a folder of mode 700, which the TechLead's session reads. The Owner's Query
  `tech_lead_token` also signs a TechLead token. `engineer/1` signs an Engineer token at each start of an Engineer: the
  ClaudeCode Adapter has the Card's Linux user write it to its own home (conductor#107), so no other Engineer can read
  it. The Authenticator checks each token. The Tokens are their own top-level boundary, so each of them may call it.

  The secret is safe from the processes of every other Linux user: each Engineer runs as its Card's Linux user, which
  cannot read the memory, the environment or the files of Conductor's user.

  **Bound:** the token folder holds the `tech-lead` file, under 1 KB, and the files that a copy of Conductor before
  conductor#107 wrote for its Engineers (guides/architecture/capacity.md).

  **Remover:** each start writes the `tech-lead` file again. The token of a Card goes with the home of its Linux user.
  An old file of a Card grants nothing: a token of a Card out of Build and Review fails its check.
  """

  # shortcut: [sc-7025b700] the TechLead runs as the Linux user of Conductor, so it can type
  # `Conductor.Tokens.tech_lead()` or `Conductor.Tokens.engineer/1` into the iex shell of the tmux session `conductor`,
  # where Conductor runs, and sign a token; the upgrade path is the TechLead's own Linux user, conductor#271

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Scope],
    exports: []

  @engineer "conductor engineer token"
  @tech_lead "conductor tech lead token"

  @handed "CONDUCTOR_TOKEN_SECRET"

  @doc """
  Sets the secret of the tokens, in memory only. The application calls it once at each start, before any process signs
  or checks a token. A standby takes the secret that the copy before it handed over in `CONDUCTOR_TOKEN_SECRET`, and
  deletes that variable, so no process that it starts gets it. Any other start makes a new random secret.
  """
  @spec start_secret() :: :ok
  def start_secret do
    secret = handed() || :crypto.strong_rand_bytes(64)
    System.delete_env(@handed)
    :persistent_term.put(__MODULE__, secret)
  end

  # The secret that the copy before handed over, or nil when there is none or it is not a secret of 64 bytes.
  defp handed do
    with text when is_binary(text) <- System.get_env(@handed),
         {:ok, <<_bytes::binary-size(64)>> = secret} <- Base.decode64(text) do
      secret
    else
      _none -> nil
    end
  end

  @doc """
  The environment that hands this copy's secret to the standby of a Deploy. Only the start of the standby's server
  gets it.
  """
  @spec hand_over_env() :: [{String.t(), String.t()}]
  def hand_over_env, do: [{@handed, Base.encode64(secret())}]

  @doc "Writes a new TechLead token to the file `tech-lead` of the token folder, for the TechLead's session."
  @spec write_tech_lead() :: :ok | {:error, File.posix()}
  def write_tech_lead, do: write("tech-lead", tech_lead())

  @doc "A new Engineer token of `card` (`<repo>#<n>`), for the start of its Engineer."
  @spec engineer(String.t()) :: String.t()
  def engineer(card), do: Phoenix.Token.sign(secret(), @engineer, card)

  @doc "A new TechLead token."
  @spec tech_lead() :: String.t()
  def tech_lead, do: Phoenix.Token.sign(secret(), @tech_lead, Conductor.Scope.tech_lead_account())

  @doc """
  What `token` proves: `{:engineer, card}`, `{:tech_lead, account}`, or `{:error, :invalid}` for a token that no key
  of Conductor signed.
  """
  @spec verify(String.t()) ::
          {:ok, {:engineer, String.t()} | {:tech_lead, String.t()}} | {:error, :invalid}
  def verify(token) do
    cond do
      card = signed(@engineer, token) -> {:ok, {:engineer, card}}
      account = signed(@tech_lead, token) -> {:ok, {:tech_lead, account}}
      true -> {:error, :invalid}
    end
  end

  # The data of `token` when this copy signed it with `salt`; nil when not.
  defp signed(salt, token) do
    case Phoenix.Token.verify(secret(), salt, token, max_age: :infinity) do
      {:ok, data} -> data
      {:error, _why} -> nil
    end
  end

  defp secret, do: :persistent_term.get(__MODULE__)

  @doc """
  The token file `name` of the token folder: `tech-lead`, or `<repo>-<n>` for an Engineer that a copy of Conductor
  before conductor#107 started. The hook of such a session reads its token there (conductor#72).
  """
  @spec file(String.t()) :: Path.t()
  def file(name), do: Path.join(folder(), name)

  defp folder, do: Application.fetch_env!(:conductor, __MODULE__)[:folder]

  # The file `name` of the token folder holds `token`. The file is empty and mode 600 before the token goes in.
  # The path is the token folder of config and a Card's repo and number, or `tech-lead`, never other text of a request.
  # sobelow_skip ["Traversal.FileModule"]
  defp write(name, token) do
    folder = folder()
    file = file(name)

    with :ok <- File.mkdir_p(folder),
         :ok <- File.chmod(folder, 0o700),
         :ok <- File.write(file, ""),
         :ok <- File.chmod(file, 0o600),
         do: File.write(file, token)
  end
end
