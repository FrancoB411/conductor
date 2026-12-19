# The Tool Policy Reads a Written Grammar of Shell Shapes, and Refuses a Command That Hides Its Words

**Status:** accepted. The TechLead chose the design in its review of
[card 409: The ToolPolicy refuses each forbidden command in a written set of shell shapes, refuses a command it cannot read, and property tests prove both](https://git.dendral.net/dendral/conductor/issues/409)
(Wed 2026-12-09). The Engineer of card 409 chose items 3 and 4. The Owner checks them at the pull request review. This
record replaces the consequence of [0034](0034-tool-policy-build.md) that says "the rules catch the common forms".

## Context

Seven deny rules of the ToolPolicy read the command line of a Bash call: the text rules. The rule for a push to master
read the line from its start (`\Agit`), so `/usr/bin/git push origin master`, `sudo git push …`, `( git push … )` and
`command git push …` passed. The splitter split the line at a `|` inside quotes. ADR 0034 accepted that "the rules
catch the common forms", but no list said which forms those are.

A shell line cannot be fully read without running it: `eval`, `bash -c`, `$(...)`, backticks and variables build the
command when it runs. So a promise that a rule refuses its command in every shape is a promise that no one can keep.

The ToolPolicy guides a cooperative session: it refuses early, with a `use` line that names the right tool. It is not
the security boundary of each rule. Gitea refuses a push to master of dendral/conductor, a protected branch. Each
Engineer runs as its Card's Linux user, which cannot read the files of Conductor (conductor#107). Two rules have no
such backstop: the rule for the label `change/irreversible`, since nothing on the server stops a label change, and
each rule of the TechLead, which runs as Conductor's own Linux user until conductor#271.

## Decision

1. **The common forms are a written grammar.** The moduledoc of `Conductor.Authorizer.ShellLine` lists the shapes:
   the separators outside quotes, quotes, redirections, the prefixes (`VAR=value`, `sudo`, `env`, `command`, `{`), a
   path to a program, subshells and groups, and git's own options `-C <dir>` and `-c k=v`. A text rule refuses its
   command in each shape of the grammar. Rejected: a rule that refuses each shape, which no reader of text can keep.
2. **A command that hides its words is refused when a forbidden word is near.** The grammar cannot read the words
   inside `eval`, `sh -c` (and `bash`, `zsh`, `dash`, `ksh`), `$(...)`, backticks, a `base64 -d` payload or a program
   that is a variable. The ToolPolicy reads each such text for the words of each rule, and refuses the call when it
   finds them. Its `use` line names the plain form of the command first, then the rule's own `use` line.
3. **A rule of a program reads the program and its arguments, not the start of the line.** The push rule refuses a
   `git push` whose refspec has master as its destination, so `git push origin feature/master-plan` and `git commit -m
   "push to master"` pass. The production rule refuses `terraform` or `tofu` with the argument `apply` or `destroy`, so
   `tofu plan -out=apply.plan` passes. A rule of words, such as the rule for the token folder, still reads the whole
   line, so it matches in each shape.
4. **StreamData properties prove both sides.** For each text rule, one property builds its forbidden commands in each
   shape of the grammar, and one builds its near misses. The generators build exactly the grammar of item 1.

## Consequences

- A rule may still miss a shape outside the grammar, such as `xargs`, `find -exec` or a script file. Gitea's protected
  master and the Card's Linux user enforce. The rule for the label `change/irreversible` and the TechLead's rules
  have no backstop until a server-side Card builds one.
- A command that hides the words of a rule for a reason of its own, such as
  `bash -c 'git push origin feature && git log master'`, is refused too. The session writes it in its plain form, and the plain rule decides.
- A new shape goes into the grammar of `ShellLine` and into the generators in the same change.
