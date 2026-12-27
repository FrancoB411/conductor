# The Tool Policy

## Purpose and Goals

> "can you guarantee you won't forget to check that? No you can't. So it's not really a change, It's a promise you can't keep." (the Owner, 2026-11-08)

This guide explains how Conductor decides which commands the TechLead and an Engineer may run. It also explains what
a refused command tells the session, and how the Owner lifts one refusal in plain text.

The design moves three goals forward:

- **Speed.** Each refusal names the tool that does the job, so the session uses the right tool at the next try.
- **Legibility.** The rules of what a session may run, and every override, live in one policy: the Authorizer policy
  of [Security and Policy](security-and-policy.md#2-authentication-and-authorization).
- **Reliability.** The coding tool's own settings keep each deny rule, so a broken hook still refuses the command.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

conductor#72 built sections 1 to 4. conductor#117 and [card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)](https://git.dendral.net/dendral/conductor/issues/121) built section 5.

(checked by review: a deny rule kept only in the hook, and not in the coding tool's own settings)

---

## 1. The Rule

- **A refused command is a deny rule of the Authorizer policy.** The Authorizer policy (LetMe) holds one action for
  a command that a session runs. The policy allows that action for the TechLead role and for the Engineer role. Each
  deny rule of the action refuses one command pattern for one role, for example `git push origin master` for the
  TechLead.
- **Each deny rule names `use`.** The `use` line is one line. It names the tool that does the job and how to call it,
  for example "use a pull request: push your branch and open the pull request".
  When no tool does the job, the `use` line contains the reason of the refusal.
- **The tool is an allow rule of the same policy.** The policy allows the tool that a `use` line names. No second
  list exists: no shell list in the harness, and no list in a skill.
- **The policy still denies by default.** The Authorizer refuses the command action for every other role and for a
  session that it cannot prove. A Command or a query that the policy does not name stays refused, as before.
- **The deny rules today.** The TechLead and each Engineer may not do these five things:
  - push to master (`use`: open a pull request). The rule reads the arguments of the `git push` command only, so a
    pull request whose base is master passes;
  - remove the label `change/irreversible` (`use`: ask the Owner);
  - send a request to `/api/hooks/` or to the `grant` Command, run the hook script, or read a token file;
  - type into the TechLead's pane: a `tmux send-keys` or `tmux paste-buffer` to the tmux session `tech-lead`
    (kept by `test/conductor/authorizer/tool_policy_test.exs`);
  - write its own settings file or the hook script.

  The last three rules protect the Owner's grant: no session can write a line in the Owner's name, and no session can
  turn the policy off. Each Engineer runs as its Card's Linux user and cannot read the TechLead's token file
  (conductor#107). The TechLead runs as the Linux user of Conductor and can read it, so the rules refuse each command
  that names the token folder, the hook script or the route of the chat, until conductor#271. A refusal never
  stops the Card: the session reads the `use` line and goes on.
- **An Engineer's file rules follow git and its Card.** An Engineer works in its Card's clone, so four more deny rules
  refuse it, and no grant lifts them. The first and the third refuse only an Engineer; the second and the fourth refuse
  the TechLead too, so it keeps AGENTS.md rules 2 and 6 (conductor#311):
  - an edit of a file outside the clone, or of a file that git ignores there. An Engineer may edit each file that git
    tracks, and may create a new file that git does not ignore. A read stays allowed, so the Engineer reads `deps/`,
    `_build/` and the guides cache;
  - a read or an edit of a secret file: `.envrc`, `.env`, the token folder, or `secret-key-base`, the key that signs
    the tokens;
  - an edit of a locked file, such as `AGENTS.md`, unless the Card's `### Implementation Plan` names it as a
    deliverable. A name in any other section of the Card does not count. So an approved deliverable
    never stops the Card;
  - a production command, such as `terraform apply` or `tofu destroy`.

  The API resolves the path of each file call against the clone, with each link followed, and asks `git
  check-ignore` whether git ignores it. The Card's Linux user runs both, since only it can read its home.
- **The tool policy guides; Gitea and the Card's Linux user enforce.** The policy refuses early and names the right
  tool, for a session that cooperates. It is not the only lock of each rule. Gitea refuses a push to the protected
  master, and each Engineer runs as its Card's Linux user, which cannot read the files of Conductor. Two rules have no
  such lock behind them: the rule for the label `change/irreversible`, and each rule of the TechLead, which runs as
  Conductor's own Linux user until conductor#271. A session that takes the label off gains no merge: "Once
  Irreversible, the Owner approves the merge" ([Card Lifecycle](card-lifecycle.md#the-owners-two-approvals)) (kept by
  `test/conductor/core/lifecycle/reversible_test.exs` and `test/laws/lifecycle_laws_test.exs`).
- **A rule reads a written set of shell shapes.** Seven rules read the command line of a Bash call. A shell line
  cannot be fully read without running it, so the moduledoc of `Conductor.Authorizer.ShellLine` writes the grammar of
  the shapes that the rules read. A rule refuses its command in each of those shapes, and lets a near miss pass, such
  as a push to the Card's branch. Property tests build each shape
  (kept by `test/conductor/authorizer/tool_policy_shapes_test.exs`).
- **A command that hides its words is refused, and its `use` line names the plain form.** The shapes do not reach
  inside `eval`, `sh -c`, `$(...)`, backticks or `base64 -d`. When a forbidden word of a rule is in such a text, the
  policy refuses the call. Its `use` line names the command in its plain form, then the rule's own `use` line, so the
  session writes the command plainly and the rule decides (kept by `test/conductor/authorizer/tool_policy_test.exs`).
- **A deny rule can name one role and how the command runs.** The TechLead may not run a long command, such as
  `make start` or `mix test`, in the foreground (`use`: the same command with `run_in_background: true`), so the
  Owner always gets an answer while it runs. The rule refuses the TechLead only, and only when the Bash call's
  `run_in_background` is not true.
- **An Engineer asks with a comment, never with a dialog** (kept by `test/conductor/tool_policy_test.exs`). The deny
  rule `ask_with_comment` refuses each call of the question tool of an Engineer (`use`: write the question as a Card comment that starts with `Question:`, then end the
  turn). A dialog blocks the Engineer, and no comment of the TechLead reaches a session that waits on a dialog. The
  Engineer's hook marks the comment `from=engineer question`, so Conductor waits for the TechLead, whose to-do list
  quotes the question ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)). The TechLead still
  asks the Owner with the question tool. Claude Code's own settings of an Engineer deny the question tool too, so a
  broken hook still refuses it.

## 2. The Adapter

- **The Adapter writes the coding tool's settings from the policy.** The AI Coding Tool module of the AI Session
  Adapter (ClaudeCode today) reads the policy and writes the settings of each session, TechLead or Engineer, before
  the session starts. The settings hold the deny rules and one hook that runs before each tool call. They also hold
  the hooks of the scan of section 3: one at the end of each turn, and one after each tool call.
- **The settings file is the session's local settings.** ClaudeCode writes `.claude/settings.local.json` in the folder
  of the session. Claude Code reads this file again while the session runs, so a grant takes effect at once. Claude
  Code reads a file of `--settings` only at its start, so ClaudeCode does not use one. The folder of an Engineer is
  its clone, and git ignores the file there. The folder of the TechLead is `<Engineer folder>/tech-lead`, because the
  Owner's own session runs in the TechLead's old folder, and must not get the TechLead's rules.
- **The TechLead's Commands are tools, not commands.** The TechLead's session gets the `conductor` MCP server, the
  API's `/api/mcp` (conductor#311). Claude Code allows its tools with no permission dialog, as the API's Authorizer
  decides each call. So the TechLead types no command that sends a token, and the rule that refuses the token folder
  is still whole.
- **Each Engineer gets the same server with its own token.** An Engineer's session gets the `conductor` MCP server
  too, whose header option reads the Engineer token of its Card from the home of the Card's Linux user (conductor#341).
  The server lists to the Engineer only the tools that the Authorizer allows it on its own Card, such as `ci_log` and
  `card`. An
  Engineer reads only its own Card: a tool call that names another Card is refused (kept by
  `test/features/conductor_341_test.exs`).
- **The deny rules stay in the settings.** The hook asks Conductor first and prints the `use` line. When the hook
  breaks, or Conductor does not answer, the deny rule of the settings still refuses the command. That refusal shows
  no `use` line. A rule whose command the patterns of Claude Code cannot name has no deny rule in the settings, so
  only the hook refuses it. The rule for the label Irreversible is such a rule: the Gitea tool names a label by its
  number, so the hook reads the number of each label of the Card from the StateKeeper. The rule for a file outside
  the clone or ignored by git is such a rule too. The settings of an Engineer deny the secret files by name, and each
  locked file that its Card does not name.
- **An Engineer's one allow rule is the push of its own branch.** Claude Code's auto mode classifier guards each
  command on top of the policy, and it refused Engineers' pushes with no prompt, so their Cards waited on the Owner
  (conductor#506). So the settings of an Engineer allow `git push origin engineer/<n>-*`, with or without `-u`, for
  the number `<n>` of its Card, and nothing more. Claude Code checks each simple command of a chained line on its
  own, and a deny rule wins over an allow rule, so a push to master stays refused. On 2026-12-17 the Owner refused a
  broader allow rule, or a hook that allows each call, as a security risk (kept by
  `test/conductor/adapters/ai_session/claude_code/session_settings_test.exs`). A push of the Engineer's branch to
  master stays refused by the policy (kept by `test/conductor/authorizer/policy_test.exs`).
- **Each session start writes the settings again.** The SessionStart hook of each session, also after a restart and a
  `/clear`, has the API write the settings with the rules that the live grants of its account lift, and, for an
  Engineer, with the locked files of its Card. Until that write lands, the settings of a new session lift no rule:
  the safe side.
- **Each session holds the skills of dendral/guides at master.** ClaudeCode copies each skill into the skills folder
  of the session's Linux user (kept by `test/features/conductor_624_test.exs`). It copies them with each write of the
  settings and at each start of the TechLead.
  [The moduledoc of `ClaudeCode.Skills`](../../lib/conductor/adapters/ai_session/claude_code/skills.ex) says how.
  It removes only a skill that it wrote (kept by
  `test/conductor/adapters/ai_session/claude_code/skills_test.exs`).
- **The Adapter owns the hook file.** The hook script lives in `priv/adapters/claude_code/`, as every file of an
  Adapter does ([Modules](modules.md#7-conductoradapters-libconductoradapters)).
- **Another coding tool gets another module.** A new AI Coding Tool needs a new module of the AI Session Adapter, which
  turns the same policy into that tool's own settings and hook. The policy does not change.

## 3. The Hook

- **The hook sends each command to the API.** Before each command, the hook sends the command to Conductor's API with
  the session's token: the Engineer token or the TechLead token
  ([Security and Policy](security-and-policy.md#3-engineer-isolation-and-tokens)). The route is
  `POST /api/hooks/pre_tool_use`. The hook sends the command to the front door, port 4010, which leads to the copy
  that holds the lock ([UI and Operations](ui-and-operations.md#4-blue-and-green-deploys-and-rollback)). (kept by
  `test/features/conductor_132_test.exs`)
- **The Authenticator and the Authorizer answer.** The Authenticator checks the token and builds the scope. The
  Authorizer answers allow, or deny with the `use` line of the rule.
- **The hook prints the `use` line.** On a deny, the hook prints the `use` line as the reason of the refusal. The coding
  tool shows the reason to the session, so the session calls the named tool next.
- **The hook marks each comment of an Engineer.** When the Authorizer allows an Engineer's comment write of the Gitea
  tools, the API answers with the same call and the marker `<!-- from=engineer -->` at the end of the comment, and the
  hook gives that call to the coding tool. Conductor, the TechLead and the Engineers write with one Git host account,
  so the marker alone tells Conductor not to send the Engineer its own comment back. (kept by
  `test/features/conductor_350_test.exs`)
- **The hook waits 2 seconds at most.** When the API does not answer in time, the hook gives no answer, and the coding
  tool's settings decide. The deny rules of the settings still refuse each refused command. The hook of a live session
  gives up before the 5-second limit that the settings give Claude Code, so Claude Code never stops a hook that still
  waits (kept by `test/conductor/adapters/ai_session/claude_code/session_settings_test.exs`).

- **The hook scans each reply and each tool output.** At the end of each turn, the Stop hook sends the session's
  reply to `POST /api/hooks/stop`. A reply that holds a secret form of the secret redaction
  ([Modules](modules.md#5-conductorcore-libconductorcore)) or a session path goes back to the session, with each form
  named and no value shown. The session writes the reply again. A reply of the TechLead also keeps the Owner's reply
  rules: each time in Eastern, no cleanup by hand asked of the Owner, no command handed to the Owner that the session
  may run, and each Card named with its title. The hook refuses once per turn. The Stop hook runs after the Owner sees
  the reply: the refusal makes the session write a reply that keeps the rules, and teaches it the rule it broke. After
  each tool call, the PostToolUse hook sends the output to `POST /api/hooks/post_tool_use`; an output with a secret
  form or a session path gets a note that the session must not show it to the Owner.
- **Each refusal and each warning of Conductor has a count.** The hook adds one to the count of each rule that refused a tool call or a reply, or that warned about a tool output. Conductor keeps one count for each day in UTC, hook, rule and role, and never the command or the text. The TechLead reads the counts of the last days with the query `refusals`, so the Owner decides on numbers which rules to keep. The answer of the hook never waits for the count (kept by `test/features/conductor_761_test.exs`). A new rule of the tool policy or of the reply scan gets a count too. (kept by `test/conductor/inputs/api/refusal_counts_test.exs`)
- **A TechLead proposal ends with a Checked line, and each quote is at its line of a repo file.** A reply that proposes a fix ends with `Checked: <repo>/<path>:<line> "<short quote>"` as its last line. The line contains one item for each line of a file that the TechLead read. So the Owner reads the answer first and still sees the evidence. The Stop hook reads each file at master through the GitHost. It refuses a proposal with no closing Checked line, an item that is no file of a repo, or a quote that is not at its line. It proves that the TechLead read the line, not that it understood it. (kept by `test/conductor/core/reply_scan_test.exs`)
- **A TechLead reply has no prose sentence of more than 25 words.** The Stop hook counts the words of each prose sentence of a TechLead reply, with the limit of the communication guide. It splits the sentences at each line break too, so each list item and each heading is a sentence of its own. It never counts code, table rows, links and URLs. The hook checks only two style rules: this one and the next one. With a word count and a word list, the hook gives the same answer each time. For the other style rules, a reader must judge. (kept by `test/conductor/core/reply_scan_test.exs`)
- **The Stop hook refuses a TechLead reply in which data acts.** The rule is in the [communication style guide](https://git.dendral.net/dendral/guides/src/branch/master/communication-style-guide.md#use-the-ubiquitous-language): code and people act, and data does not. The hook finds each place where a word for data, such as Card or file, is right before an action, such as waits or holds. So it refuses "the Card waits", and it accepts "the Engineer of the Card waits". It skips code, quoted text and links. The two word lists are in `Conductor.Core.DataActs`, and the hook misses each word that is not on them. (kept by `test/conductor/core/reply_scan_test.exs`)
- **The TechLead's start text contains the homework rule, then the style guide, under 9,500 characters.** The SessionStart hook gets the text of `priv/prompts/tech_lead/session_start.md`: first the homework rule, then the guide parts of dendral/guides at master, then the Commands. Claude Code keeps 10,000 characters of a hook's output, so for a guide that does not fit, or that the GitHost does not give, Conductor writes one line that names it. (kept by `test/features/conductor_310_test.exs`)
- **Each start text contains the three guide parts and is under 9,500 characters.** The start text of the TechLead, of each Engineer and of each subagent contains three parts of dendral/guides at master: the communication style guide, the ubiquitous language guide, and the section "Know the Why First" of `how-we-work.md`. One line after them links Conductor's own term list, `guides/ubiquitous-language.md`. So each writer writes the Owner's intention in the project's words. A part that the GitHost does not give becomes one line that names its file. (kept by `test/conductor/inputs/session_start_test.exs`)
- **Each MCP tool's instructions live once, in its own text.** The text of each tool, `priv/prompts/tools/<name>.md`, says what the tool does and when to use it. The TechLead's start text names a tool only for a list that the tool needs, such as the Checks of `run_check_again`. So the start text has room for the guides, and the two texts never contradict each other. (checked by review: the reviewer compares each prompt paragraph about a tool with `priv/prompts/tools/<name>.md`)
- **Each session gets its task back after a `/clear` or a compaction.** Claude Code runs the SessionStart hook at each start, resume, `/clear` and compaction, and the API answers the TechLead and each Engineer with its own context. The TechLead's start text names its newest hand-off, the file that `restart_tech_lead` names, and tells it to call `to_do` first. An Engineer's start text is its first prompt with its Card, then the guide parts. Each text has the same 9,500-character limit and the same one-line fallback. (kept by `test/features/conductor_81_test.exs`)
- **The TechLead keeps one session; it restarts only for a change of model or tool, or on the Owner's word.** Claude Code compacts the TechLead's context when it fills, and the SessionStart hook gives it its task and its newest hand-off again. No prompt of the TechLead tells it to restart before its context runs out, so the Claude app never archives the Owner's chat in the middle of work. The TechLead keeps its hand-off current at each decision. (kept by `test/features/conductor_362_test.exs`)
- **Each subagent gets the style guide.** The SubagentStart hook of the TechLead's session and of each Engineer's session sends the start of the subagent to the API, and the API answers with the guide parts, the communication style guide first, as the subagent's context. The built-in `web-fetch` subagent runs the SubagentStart hooks of managed settings only, so it gets no guide. (kept by `test/features/conductor_81_test.exs`)
- **One list of tools for each session.** The MCP route lists to each session the tools that the Authorizer allows it, as `Conductor.Inputs.API.Tools.list/1` gives them. No prompt holds a second list. (kept by `test/features/conductor_81_test.exs`)
- **Each line of the Owner gets the reminder.** The UserPromptSubmit hook of the TechLead answers each line of the Owner with `priv/prompts/tech_lead/reminder.md`, the detail levels of the style guide, as context. The line still grants as section 4 says. (kept by `test/features/conductor_310_test.exs`)

## 4. The Owner's Override

- **The Owner grants an override in plain text.** Some refusals are right in general and wrong once. The Owner then
  writes one line, for example "the tech lead may push the vault to master once", in the TechLead's chat. The
  TechLead's UserPromptSubmit hook sends the line to `POST /api/hooks/user_prompt_submit`, and the grant is the
  Owner's. The Owner can also send the line from the Owner's own terminal with the `grant` Command. The Authorizer
  reads the parts of the grant into fields, and Conductor keeps the Owner's line as written. The Owner edits no
  settings file.
- **The line has a fixed form.** No AI reads the line: Conductor reads it with fixed words only, in eight
  forms:
  - `<who> may <what> once` (or `twice`, or `<n> times`), where `<who>` is "the tech lead" or "the engineer of
    `<repo>#<n>`", and the words of `<what>` name one deny rule;
  - `remove Irreversible from <repo>#<n>`, which lets the TechLead remove the label once;
  - `move <repo>#<n>[, <repo>#<n>][ and <repo>#<n>] into Build`, which makes one grant of the TechLead for each Card.
    The TechLead spends it with the tool `move_into_build`, which moves the Card into Build once
    ([Card Lifecycle](card-lifecycle.md#the-owners-two-approvals));
  - `merge <repo>#<n>`, which makes one grant of the TechLead for that Card. The TechLead spends it with the tool
    `approve_merge`, which approves the merge of the Irreversible Card once
    ([Card Lifecycle](card-lifecycle.md#the-owners-two-approvals));
  - `set <setting> to <value>`, which makes one grant of the TechLead for that runtime Setting and that whole number.
    The TechLead spends it with the tool `set_setting`, which saves the Setting once
    ([UI and Operations](ui-and-operations.md#3-controls-and-token-tracking)). The Command checks the name and the
    range of the Setting at the save, as it does for the Owner;
  - `withdraw the grants of <who>`;
  - `yes`, `go` or `do it`, alone on the line, which grants the move into Build of the one Card that the TechLead's
    last reply offers. Conductor reads the offer from the last non-blank line of that reply, in the fixed form
    "Start card `<repo>#<n>`: `<title>`?", such as "Start card conductor#460: The milestone is the Epic?". So "yes"
    grants only the move that the Owner saw asked. A "yes" to any other question grants nothing;
  - `build <card>[, <card>][ and <card>]`, or `start` in place of `build`, which grants as the `move` form does. A
    `<card>` is `<repo>#<n>`, or a bare `<n>`, as in "build 446". Conductor looks for a bare number among the Cards that
    it holds and the Cards in Draft on the Board. The number names a Card when exactly one of them has it. When Cards of
    two repos have it, the line grants nothing, and the reply names the repos.

  Any other line of the chat grants nothing. (kept by `test/architecture/no_ai_reads_a_grant_test.exs`,
  `test/features/conductor_447_test.exs` and `test/features/conductor_461_test.exs`)
- **A bare number names the same Card before and after a restart.** Conductor holds no Draft Card after a start. So for
  a line with a bare number, and for no other line, the DraftCards Sensor reads the Draft column from Gitea. When that read
  fails, a number that no held Card has grants nothing, and the reply says that Conductor could not read the Board.
  (kept by `test/features/conductor_713_test.exs` and `test/conductor/inputs/api/bare_number_test.exs`)
- **Only an Owner line reaches the grant reader.** (kept by `test/conductor/inputs/api/hook_route_test.exs`)
  The hook route hands a line of the TechLead's chat to the grant reader only when the sender rule of section 3 of
  [Loop and State](loop-and-state.md#3-sensors) names the Owner as its sender. The to-do list that Conductor types, a
  prompt of the TechLead and the wake-up of a background job grant nothing, also when their text names a grant, and get
  no reminder.
- **An offer lasts while the TechLead waits between turns.** "yes" reads the TechLead's last reply only while its
  session state is `Stop`, the end of a turn. The StateKeeper derives that state from the `EngineerHook` Fact of the
  `Stop` and saves it, so the offer outlives a restart of Conductor. Each line typed into the chat, also one that
  Conductor types, starts a turn and ends the offer, so a second "yes" or an old offer grants nothing. (kept by
  `test/features/conductor_461_test.exs` and `test/conductor/inputs/api/offer_test.exs`)
- **Only the Owner's click in the TechLead's session grants.** The TechLead offers a Card with the question tool, and one option is a grant line, such as "start conductor#506". The TechLead's PostToolUse hook sends the answer to `POST /api/hooks/post_tool_use`, and Conductor reads the clicked label as the Owner's typed line, with `via` "tech lead click". Only an option that the Owner clicked counts: an answer typed in place of an option, a skipped question, a dialog that ended while the Owner was away, a subagent's question and an Engineer's question grant nothing. The deny rule `answer_own_question` refuses a question of the TechLead whose input already holds answers, so the model cannot click. Only `Conductor.Inputs.API.OwnerLine`, which reads the answer, and that deny rule know the question tool, so the grant lines and the Commands stay the same for each AI Coding Tool, and every typed path still grants. (kept by `test/conductor/inputs/api/hook_route_test.exs`)
- **The grant is at the start of the line.** A grant in the middle of a line grants nothing. After the `remove Irreversible`,
  the `move`, the `merge` and the `set` forms, the Owner may write more words, split from the grant by a comma, a full stop or a
  space, for example "move conductor#81 into Build, next". Those words do not count. After the Cards of the `build`
  form, only a comma or a full stop splits off more words, so "build 446 failed again" grants nothing. (kept by
  `test/features/conductor_349_test.exs` and `test/conductor/authorizer/grant_line_test.exs`)
- **Only the Owner role grants.** The Authorizer refuses the `grant` Command for every other role. The TechLead or an
  Engineer can ask the Owner for a grant. No other role spends a grant of the TechLead: the Authorizer refuses
  `move_into_build`, `approve_merge` and `set_setting` for an Engineer. (kept by `test/features/conductor_325_test.exs` and
  `test/features/conductor_336_test.exs`)
- **One grant per Card, spent once.** A Card has one live grant of a move into Build at most. A line that grants the
  move of a Card that has one records no second grant, so "yes", "build 446" and "move conductor#446 into Build" give
  the same grant, and it moves the Card once. A move that the Board refuses spends no grant: the grant is live again,
  with its first time limit. The TechLead then puts the Card in Draft and moves it with no new line of the Owner.
  (kept by `test/conductor/inputs/api/one_grant_per_card_test.exs`)
- **One grant covers one account and one rule.** A grant names the account that it covers, the deny rule that it
  lifts, and the Card or the count of uses that it is for.
- **A grant of a Setting names one Setting and one value.** The TechLead saves only that value of that Setting. A call
  with another value, or with two Settings, gets a refusal that names the line the Owner writes to grant it, and
  Conductor does not change the Setting. (kept by `test/features/conductor_336_test.exs`)
- **A grant ends at the first of four events.** The count of uses runs out. Its Card reaches Done. Its time limit
  (`write_grant_max_min`) passes. The Owner withdraws it.
- **The StateKeeper records each grant as a Fact of the account.** It keeps each grant and each use of a grant in the
  store of the Facts of an account, with the time and the reason of its end. A grant for a Card ends when the Card
  reaches Done. A grant whose time limit passes ends at the next command of its account.
- **The Authorizer reads the grant.** A deny rule with a live grant for the account answers allow, and the Authorizer
  records the use.
- **The Adapter closes the one gap.** The deny rule of the settings would refuse a granted command. So the Adapter
  writes no deny rule for a command that has a live grant, and writes the deny rule again when the grant ends. The
  harness grant of `pull_request_approve_locked_files_on_grant` (harness#578) works the same way.

## 5. The Events

- **The hook call is also a session event.** The same API call tells Conductor what the session does. The API hands
  each hook that it answers with success to the EngineerState Sensor, which records it as a Fact
  ([Loop and State](loop-and-state.md#3-sensors)). The hook makes one call for the decision and the event. Each
  session also sends each prompt and each notice, such as a permission dialog, to `POST /api/hooks/user_prompt_submit`
  and `POST /api/hooks/notification`, so Conductor sees the dialogs of the session. A reply that the scan refuses does
  not end the turn, so its `Stop` is no event.
- **The session's wrapper sends the exit.** A process that crashes sends no hook. So the ClaudeCode Adapter runs the
  AI Coding Tool of each Engineer in a wrapper, the program of its tmux session. When the tool ends, also after a crash
  or a signal, the wrapper sends the Card, the exit code and the start of the session to
  `POST /api/hooks/session_end` with the Engineer token. Then the wrapper ends with the exit code of the tool. The
  tool stays in the foreground of the session's terminal, so it gets Ctrl-C, a resize and the hang-up of the session as
  it does with no wrapper.
- **Only the Engineer of the Card reports its end.** The Authorizer refuses a report that names another Card than the
  token's Card, and Conductor records nothing for that Card.
- **The API counts the tokens.** No hook carries token counts. So the SessionEnd Sensor counts the tokens of the
  session from the transcripts of the AI Coding Tool in the Card's clone, written since the start of the session. The
  StateKeeper records the exit code, the token counts and the time of the end as a Fact of the Card. The wrapper reads
  no transcript and parses no JSON.
- **The wrapper waits as long as the hook.** The wrapper waits for the API no longer than the hook does (section 3),
  so a session ends in 10 seconds or less after its tool, even on a busy machine where the start of Elixir takes
  seconds. A report that the API does not take goes to the log of the session, beside the Card's clone. (kept by
  `test/features/conductor_117_test.exs`)
