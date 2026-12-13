Card {{card}} is a Card of the Epic {{epic}}: the milestone that holds the Card, whose description holds the Feature. The Scenarios of the Epic's Feature are its definition of done, and they run as the Epic test. The Check EpicTestMatchesFeature keeps the Card in Build until the Epic test on its branch holds each Scenario of the newest Feature; tag each Scenario that does not pass yet with `@tag :gap` in the runner. The Feature of the Epic {{epic}}:

```gherkin
{{feature}}```
<!-- from=conductor -->
