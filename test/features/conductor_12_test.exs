defmodule Conductor.Features.Conductor12Test do
  # dendral/conductor#12: every Command and Query takes a Scope first and asks the Authorizer, which denies by default.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-12.feature"

  alias Conductor.Authorizer
  alias Conductor.Authorizer.Policy
  alias Conductor.Check.ScopeFirst
  alias Conductor.Scope

  @roles [:owner, :tech_lead, :engineer]

  # Scenario: A Scope holds the Account and its Role

  defgiven ~r/^the Account dendral-tech-lead with the Role TechLead\z/, _, _ do
    {:ok, %{account: "dendral-tech-lead", role: :tech_lead}}
  end

  defwhen ~r/^Conductor builds its Scope\z/, _, %{account: account, role: role} do
    {:ok, %{scope: %Scope{account: account, role: role}}}
  end

  defthen ~r/^the Scope holds the Account and the Role\z/, _, %{scope: scope} do
    assert %Scope{account: "dendral-tech-lead", role: :tech_lead} = scope
  end

  # Scenario: The CommandPicker acts with the system Scope

  defgiven ~r/^no Account\z/, _, _ do
    :ok
  end

  defwhen ~r/^Conductor builds the system Scope\z/, _, _ do
    {:ok, %{scope: Scope.system()}}
  end

  defthen ~r/^the Scope has the Role system and no Account\z/, _, %{scope: scope} do
    assert %Scope{account: nil, role: :system} = scope
  end

  # Scenario: The Authorizer denies an action that no rule allows

  defgiven ~r/^any Scope and an action that no rule of the policy allows for its Role\z/, _, _ do
    scopes = [Scope.system() | Enum.map(@roles, &%Scope{account: "account-#{&1}", role: &1})]

    # An action the policy does not name, for every Role; and each action of the policy, for every Role but the Owner.
    unnamed = for scope <- scopes, do: {scope, :not_an_action_of_the_policy}

    named =
      for scope <- scopes,
          action <- actions(),
          scope.role not in allowed_roles(action),
          do: {scope, action}

    {:ok, %{asks: unnamed ++ named}}
  end

  defwhen ~r/^the action asks the Authorizer\z/, _, %{asks: asks} do
    {:ok,
     %{answers: Enum.map(asks, fn {scope, action} -> Authorizer.authorize(scope, action) end)}}
  end

  defthen ~r/^the Authorizer answers unauthorized\z/, _, %{answers: answers} do
    assert answers != []
    assert Enum.all?(answers, &(&1 == {:error, :unauthorized}))
  end

  # Scenario: The Owner may do every action

  defgiven ~r/^the Owner's Scope and any action of the policy\z/, _, _ do
    owner = %Scope{account: "dendral-owner", role: :owner}
    {:ok, %{asks: for(action <- actions(), do: {owner, action})}}
  end

  defthen ~r/^the Authorizer answers ok\z/, _, %{answers: answers} do
    assert answers != []
    assert Enum.all?(answers, &(&1 == :ok))
  end

  # Scenario: A Command or Query with no Scope fails the build

  defgiven ~r/^a public function of a Command or Query module whose first argument is not a %Conductor.Scope\{\}\z/,
           _,
           _ do
    source = """
    defmodule Conductor.Commands.Wake do
      use Conductor.Command

      def run(card), do: card
    end
    """

    {:ok, %{source: source}}
  end

  defwhen ~r/^the Engineer runs mix credo --strict\z/, _, %{source: source} do
    source_file = Credo.SourceFile.parse(source, "lib/conductor/commands/wake.ex")
    {:ok, %{issues: ScopeFirst.run(source_file, [])}}
  end

  defthen ~r/^Credo fails and names the module, the function and the line\z/, _, %{issues: issues} do
    assert [issue] = issues
    assert issue.message =~ "Conductor.Commands.Wake"
    assert issue.message =~ "run/1"
    assert issue.line_no == 4
  end

  # Scenario: The decision is recorded

  defgiven ~r/^the conductor repo after this card\z/, _, _ do
    :ok
  end

  defwhen ~r/^a reader opens docs\/decisions\/\z/, _, _ do
    {:ok, %{records: Path.wildcard("docs/decisions/[0-9][0-9][0-9][0-9]-*.md")}}
  end

  defthen ~r/^one record says why every Command and Query takes a Scope and asks a LetMe policy, with the alternatives it weighed\z/,
          _,
          %{records: records} do
    texts = Enum.map(records, &File.read!/1)

    assert [text] = Enum.filter(texts, &(&1 =~ "Conductor.Scope" and &1 =~ "LetMe"))
    assert text =~ "## Context"
    assert text =~ "## Decision"
    assert text =~ "## Alternatives"
  end

  defp actions, do: Enum.map(Policy.list_rules(), & &1.action)

  # The Roles that an allow of the action's rule names (`allow role: :owner`), read from the rule's LetMe expression.
  defp allowed_roles(action) do
    rule = Enum.find(Policy.list_rules(), &(&1.action == action))
    roles(rule.expression)
  end

  defp roles(%{fun: :role, args: args}), do: [List.last(args)]
  defp roles(%{children: children}), do: Enum.flat_map(children, &roles/1)
  defp roles(_expression), do: []
end
