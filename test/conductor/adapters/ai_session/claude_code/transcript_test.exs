defmodule Conductor.Adapters.AISession.ClaudeCode.TranscriptTest do
  @moduledoc """
  The token count of a Claude Code session from its transcripts (lib/conductor/adapters/ai_session/claude_code/
  transcript.ex, conductor#117). The contract test reads a transcript that Claude Code 2.1.316 wrote for a real session
  (test/fixtures/transcripts/one-line-per-message.jsonl, with its request and attachment lines left out). Its
  numbers are the sums of its two replies, and the same as the totals that Claude Code wrote for the session's model in
  its `cost-state` line.
  """
  use ExUnit.Case, async: true

  alias Conductor.Adapters.AISession.ClaudeCode.Transcript

  @moduletag :tmp_dir

  @recorded Path.expand("test/fixtures/transcripts/one-line-per-message.jsonl")
  @tokens %{input: 4, cache_write: 23_886, output: 139, cache_read: 64_147}
  @clone "/var/lib/conductor/engineers/conductor-117"

  setup %{tmp_dir: tmp} do
    folder = Path.join(tmp, "-var-lib-conductor-engineers-conductor-117")
    File.mkdir_p!(folder)
    %{projects: tmp, folder: folder}
  end

  test "a transcript that Claude Code recorded gives its input, output and cache-read tokens (contract)",
       %{projects: projects, folder: folder} do
    File.cp!(@recorded, Path.join(folder, "session.jsonl"))
    assert Transcript.token_use(projects, @clone, 0, :conductor) == {:ok, @tokens}
  end

  test "the folder is the clone's path with each character that is not a letter or a digit as -",
       %{
         projects: projects
       } do
    File.mkdir_p!(Path.join(projects, "-home-a-b-conductor-117"))
    File.cp!(@recorded, Path.join([projects, "-home-a-b-conductor-117", "session.jsonl"]))

    assert Transcript.token_use(projects, "/home/a.b/conductor_117", 0, :conductor) ==
             {:ok, @tokens}
  end

  # The folder that Claude Code 2.1.316 wrote for the clone of the real-claude test of conductor#117, whose path has
  # 287 characters. The path is recorded as it was then, with the module name of before conductor#292, since the hash
  # of Claude Code's folder name comes from it; the split of that name keeps the search of conductor#292 off a fact
  # of the past, as it keeps off the decision records.
  test "a folder name of over 200 characters keeps its first 200, then - and the hash of the path, as Claude Code's",
       %{projects: projects} do
    path =
      "/home/dendral-session/conductor-engineers/conductor-117/tmp/" <>
        "Conductor.Adapters." <>
        "Engineer.ClaudeCodeSessionEndTest/" <>
        "test-Ctrl-C-twice-ends-a-real-Engineer-session,-and-Conductor-holds-its-exit-and-its-tokens-" <>
        "(conductor-117)-22fb19e3/engineers/conductor-117000"

    folder =
      Path.join(
        projects,
        "-home-dendral-session-conductor-engineers-conductor-117-tmp-Conductor-Adapters-Engineer-" <>
          "ClaudeCodeSessionEndTest-test-Ctrl-C-twice-ends-a-real-Engineer-session--and-Conductor-holds-" <>
          "its-exit-and-its-to-rb2vkf"
      )

    File.mkdir_p!(folder)
    File.cp!(@recorded, Path.join(folder, "session.jsonl"))
    assert Transcript.token_use(projects, path, 0, :conductor) == {:ok, @tokens}
  end

  test "a reply written once for each content block counts once, by its message id and request id",
       %{projects: projects, folder: folder} do
    reply = @recorded |> File.read!() |> String.split("\n") |> Enum.find(&(&1 =~ ~s("assistant")))
    File.write!(Path.join(folder, "session.jsonl"), Enum.join([reply, reply, reply], "\n"))
    %{"message" => %{"usage" => usage}} = Jason.decode!(reply)

    assert Transcript.token_use(projects, @clone, 0, :conductor) ==
             {:ok,
              %{
                input: usage["input_tokens"],
                cache_write: usage["cache_creation_input_tokens"],
                output: usage["output_tokens"],
                cache_read: usage["cache_read_input_tokens"]
              }}
  end

  test "a /clear and a subagent count with the session, and a file of an older session does not",
       %{projects: projects, folder: folder} do
    [first, second] =
      @recorded |> File.read!() |> String.split("\n") |> Enum.filter(&(&1 =~ ~s("assistant")))

    File.write!(Path.join(folder, "session.jsonl"), first)
    File.write!(Path.join(folder, "after-clear.jsonl"), second)
    subagent = Path.join([folder, "session", "subagents", "agent-a1.jsonl"])
    File.mkdir_p!(Path.dirname(subagent))
    File.write!(subagent, second |> String.replace("msg_", "msg_sub_"))
    older = Path.join(folder, "older.jsonl")
    File.cp!(@recorded, older)
    since = System.os_time(:second) - 60
    File.touch!(older, since - 3_600)

    {:ok, tokens} = Transcript.token_use(projects, @clone, since, :conductor)
    {:ok, one} = one_reply(projects, folder, first)
    {:ok, two} = one_reply(projects, folder, second)

    assert tokens == %{
             input: one.input + 2 * two.input,
             cache_write: one.cache_write + 2 * two.cache_write,
             output: one.output + 2 * two.output,
             cache_read: one.cache_read + 2 * two.cache_read
           }
  end

  test "a clone with no transcript used no token", %{projects: projects} do
    assert Transcript.token_use(projects, "/var/lib/conductor/engineers/none-1", 0, :conductor) ==
             {:ok, %{input: 0, cache_write: 0, output: 0, cache_read: 0}}
  end

  test "a line that is not JSON, or no reply, counts nothing", %{
    projects: projects,
    folder: folder
  } do
    File.write!(Path.join(folder, "session.jsonl"), ~s(not json "assistant"\n{"type":"user"}\n))

    assert Transcript.token_use(projects, @clone, 0, :conductor) ==
             {:ok, %{input: 0, cache_write: 0, output: 0, cache_read: 0}}
  end

  test "a reply with no count of a kind counts 0 of that kind", %{
    projects: projects,
    folder: folder
  } do
    reply =
      Jason.encode!(%{
        "type" => "assistant",
        "requestId" => "req_1",
        "message" => %{"id" => "msg_1", "usage" => %{"input_tokens" => 5, "output_tokens" => nil}}
      })

    File.write!(Path.join(folder, "session.jsonl"), reply)

    assert Transcript.token_use(projects, @clone, 0, :conductor) ==
             {:ok, %{input: 5, cache_write: 0, output: 0, cache_read: 0}}
  end

  test "a transcript that cannot be read gives the file and the reason", %{
    projects: projects,
    folder: folder
  } do
    unreadable = Path.join(folder, "session.jsonl")
    File.mkdir_p!(unreadable)

    assert Transcript.token_use(projects, @clone, 0, :conductor) ==
             {:error, {unreadable, :eisdir}}
  end

  # The tokens of the one reply `line`, alone in a folder of its own.
  defp one_reply(projects, folder, line) do
    alone = folder <> "-alone"
    File.mkdir_p!(alone)
    File.write!(Path.join(alone, "one.jsonl"), line)
    result = Transcript.token_use(projects, @clone <> "-alone", 0, :conductor)
    File.rm_rf!(alone)
    result
  end
end
