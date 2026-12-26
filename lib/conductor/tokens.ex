defmodule Conductor.Tokens do
  @moduledoc """
  Signs and checks the Engineer token and the TechLead token (guides/architecture/security-and-policy.md, section 3;
  docs/decisions/0029-api-and-authenticator.md).

  Conductor signs each token with `Phoenix.Token` and the Endpoint's `secret_key_base` (conductor#311). Each copy loads
  that key from `~/conductor/secret-key-base` at its start (`Conductor.Start.Release`), so a token holds after a start
  by hand and after a Deploy: both copies load the same key. Each kind has its own salt, so a token checks only as its
  own kind. An Engineer token names one Card. No token ends on a clock: the Authenticator refuses an Engineer
  token when its Card is not in Build or Review.

  `write_tech_lead/0` writes the TechLead token at each start of Conductor to the file `tech-lead` of its token folder
  (config `folder`), mode 600 in a folder of mode 700, which the TechLead's session reads. The Owner's Query
  `tech_lead_token` also signs a TechLead token. `engineer/1` signs an Engineer token at each start of an Engineer: the
  ClaudeCode Adapter has the Card's Linux user write it to its own home (conductor#107), so no other Engineer can read
  it. The Authenticator checks each token. The Tokens are their own top-level boundary, so each of them may call it.

  `marker/1` signs a marker comment of Conductor, and `marker?/2` checks it (conductor#760;
  `Conductor.Adapters.GitHost.MarkerSignature`). Such a token opens no API call: it has a salt of its own.

  The key is safe from each Engineer: each one runs as its Card's Linux user, which cannot read the files, the memory or
  the environment of Conductor's user. The tool policy refuses the key file to the TechLead (the rule `secret_file`).
  What the key keeps out is a session that goes rogue, not the people who own the computer (the Owner, conductor#311).

  **Bound:** the token folder holds the `tech-lead` file, under 1 KB (guides/architecture/capacity.md).

  **Remover:** each start writes the `tech-lead` file again. The token of a Card goes with the home of its Linux user.
  """

  # shortcut: [sc-7025b700] the TechLead runs as the Linux user of Conductor, so it can type
  # `Conductor.Tokens.tech_lead()` or `Conductor.Tokens.engineer/1` into the iex shell of the tmux session `conductor`,
  # where Conductor runs, and sign a token; the upgrade path is the TechLead's own Linux user, conductor#271

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Scope],
    exports: []

  alias Phoenix.Token

  @engineer "conductor engineer token"
  @tech_lead "conductor tech lead token"
  @marker "conductor marker"

  @doc "Writes a new TechLead token to the file `tech-lead` of the token folder, for the TechLead's session."
  @spec write_tech_lead() :: :ok | {:error, File.posix()}
  def write_tech_lead, do: write(tech_lead())

  @doc "A new Engineer token of `card` (`<repo>#<n>`), for the start of its Engineer."
  @spec engineer(String.t()) :: String.t()
  def engineer(card), do: Token.sign(secret(), @engineer, card)

  @doc "A new TechLead token."
  @spec tech_lead() :: String.t()
  def tech_lead, do: Token.sign(secret(), @tech_lead, Conductor.Scope.tech_lead_account())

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

  @doc "The signature of a marker comment whose Card and text have the digest `digest` (conductor#760)."
  @spec marker(binary()) :: String.t()
  def marker(digest), do: Token.sign(secret(), @marker, digest)

  @doc "True when `token` is a signature of `marker/1` for `digest`."
  @spec marker?(String.t(), binary()) :: boolean()
  def marker?(token, digest), do: signed(@marker, token) == digest

  # The data of `token` when this copy signed it with `salt`; nil when not.
  defp signed(salt, token) do
    case Token.verify(secret(), salt, token, max_age: :infinity) do
      {:ok, data} -> data
      {:error, _why} -> nil
    end
  end

  # The Endpoint's key, from the app's config: the token of a write before the Endpoint starts checks after it.
  # Config names the Endpoint, so this module names no module of the web part (conductor#760).
  defp secret, do: Application.fetch_env!(:conductor, setting(:endpoint))[:secret_key_base]

  @doc "The TechLead's token file, `tech-lead` in the token folder, which the hooks of its session read (conductor#72)."
  @spec tech_lead_file() :: Path.t()
  def tech_lead_file, do: Path.join(folder(), "tech-lead")

  defp folder, do: setting(:folder)

  defp setting(key), do: Application.fetch_env!(:conductor, __MODULE__)[key]

  # The TechLead's token file holds `token`. The file is empty and mode 600 before the token goes in.
  # The path is the token folder of config, never text of a request.
  # sobelow_skip ["Traversal.FileModule"]
  defp write(token) do
    folder = folder()
    file = tech_lead_file()

    with :ok <- File.mkdir_p(folder),
         :ok <- File.chmod(folder, 0o700),
         :ok <- File.write(file, ""),
         :ok <- File.chmod(file, 0o600),
         do: File.write(file, token)
  end
end
