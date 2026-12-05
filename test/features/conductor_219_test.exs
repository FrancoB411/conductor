defmodule Conductor.Features.Conductor219Test do
  # Pending stubs of card 219: an agent reads each guide's Owner rule and current rule in the guide itself, and finds
  # the current decision record in the decision log. The Card turns each stub into a test first, then changes the
  # guides until it passes (conductor#138). A guide's content is proven by the Owner's review; the tests read the
  # structure: the first line, the links and the list (the shared testing guide).
  use Conductor.PendingFeature, file: "conductor-219.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/219
  # Design: guides/README.md#about-the-guides (line 1) says what a guide is for; the rule is Summary item 11 of
  # ROADMAP-DESIGN-REVIEW.md, which the Owner approved: each guide opens with one line that quotes the Owner's rule.
  # Build: for each guide of guides/architecture/, one quoted line at the top of "Purpose and Goals", from the Owner's
  # words in the records and the corrections index; a guide test in test/ reads the first line of that section.
  # Prove: given each guide in guides/, when the test reads its "Purpose and Goals", then the first line is a quote with
  # a source; the Owner reviews the wording in the pull request.
  # Capacity: none. Laws: none.
  @tag card: 219
  pending "A guide opens with the Owner's rule"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/219
  # Design: guides/README.md#about-the-guides (line 1); the rule is Summary item 12 of ROADMAP-DESIGN-REVIEW.md, which
  # the Owner approved as "simpler": one link to the decision log for each guide, and no link to a single record.
  # Build: copy each current rule that a guide cites from a record into the guide's text, then replace the record links
  # with one link to docs/decisions/ for each guide; the test counts the links (test/guide_names_test.exs reads links
  # the same way).
  # Prove: given each guide in guides/, when the guide test runs, then the guide has exactly one link whose target is
  # docs/decisions/ and no link whose target is one record file.
  # Capacity: none. Laws: none.
  @tag card: 219
  pending "A guide links the decision log once"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/219
  # Design: guides/README.md#about-the-guides (line 1); the log itself is docs/decisions/README.md, and the shared
  # decision-log guide says "Follow the newest record" with no way to find it for a topic.
  # Build: a list of topics in docs/decisions/README.md, each with its one current record, and the record rule: a
  # record needs an Owner's decision or a rejected alternative, else the choice goes in the moduledoc; old records stay.
  # Prove: given a topic with more than one record (Deploy: ADR 0009, 0028, 0038 and the prod release record), when
  # the test reads docs/decisions/README.md, then the topic names exactly one current record that exists.
  # Capacity: none. Laws: none.
  @tag card: 219
  pending "The log shows the current record"
end
