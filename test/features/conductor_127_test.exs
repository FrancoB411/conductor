defmodule Conductor.Features.Conductor127Test do
  # dendral/conductor#127: the cassette filter changes every address in each decoded string of a recorded Gitea answer.
  # req_cassette runs a `filter_sensitive_data` rule on the encoded JSON text, so an escape such as `\n` sat before the
  # address, the old rule wrote `\user@example.com`, which is not valid JSON, and req_cassette kept the whole answer.
  # Each step runs the filters of a recording (ReqCassette.Filter.apply_filters/2) with the options of
  # Conductor.Adapters.GitHost.Gitea.Cassette on an answer map: no network and no file.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-127.feature"

  alias Conductor.Adapters.GitHost.Gitea.Cassette

  # The step text holds `\n` as two characters; the decoded string of a Gitea answer holds a new line.
  defgiven ~r/^a Gitea answer with a text that holds "(?<text>[^"]+)"\z/, %{text: text}, _ do
    text = String.replace(text, "\\n", "\n")

    {:ok,
     %{
       text: text,
       interaction: %{
         "request" => %{
           "method" => "GET",
           "uri" => "http://127.0.0.1:3000/api/v1/repos/dendral/conductor/pulls",
           "query_string" => "",
           "headers" => %{},
           "body_type" => "text",
           "body" => ""
         },
         "response" => %{
           "status" => 200,
           "headers" => %{"content-type" => ["application/json"]},
           "body_type" => "json",
           "body_json" => [
             %{
               "body" => "Read AGENTS.md first." <> text <> " and the Card.",
               "user" => %{"login" => "bob", "email" => "bob@example.org"}
             }
           ]
         },
         "recorded_at" => "2026-12-06T00:00:00Z"
       }
     }}
  end

  defwhen ~r/^the Engineer records the cassette\z/, _, %{interaction: interaction} do
    recorded = ReqCassette.Filter.apply_filters(interaction, Cassette.options("conductor_127"))
    {:ok, %{answer: hd(recorded["response"]["body_json"])}}
  end

  defthen ~r/^the cassette holds "user@example.com" in place of the address\z/, _, %{
    answer: answer
  } do
    assert answer["body"] == "Read AGENTS.md first.\nuser@example.com and the Card."
    refute inspect(answer) =~ "alice@example.org"
  end

  defthen ~r/^the filter changes each other address of that answer\z/, _, %{
    answer: answer,
    text: text
  } do
    assert answer["body"] == "Read AGENTS.md first." <> text <> " and the Card."
    assert answer["user"]["email"] == "user@example.com"
  end
end
