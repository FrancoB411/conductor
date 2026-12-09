# Publish master to GitHub (conductor#398). The job publish-github of Publish to GitHub runs it in the checkout of a new
# master, after the history scan of that push passed. It pushes HEAD to master of GitHub with a normal push, never a
# force push, and then deletes each other branch of GitHub. So GitHub holds master and nothing else.
# It is Elixir, not shell (config/shell-scripts.allowed), and needs only plain elixir and git.
# usage: GH_MIRROR_TOKEN=<GitHub key> elixir scripts/publish-github.exs <GitHub repo URL>
# The key goes to git through git's environment as an HTTP header: never in a URL, an argument or a git config file.
# Each line that the script prints has the key and its header value cut out, so no log of CI shows it. The tests give
# a local bare repo as the URL.

url =
  case System.argv() do
    [url] ->
      url

    _other ->
      IO.puts("usage: GH_MIRROR_TOKEN=<GitHub key> elixir scripts/publish-github.exs <GitHub repo URL>")
      System.halt(2)
  end

key = System.get_env("GH_MIRROR_TOKEN", "")

if key == "" do
  IO.puts("FAIL: the Actions secret GH_MIRROR_TOKEN is empty, so CI cannot push to GitHub.")
  IO.puts("Add it in Gitea: the repo > Settings > Actions > Secrets.")
  System.halt(1)
end

auth = Base.encode64("x-access-token:" <> key)

# A trace of git prints each header that it sends, so the script turns each trace off.
env = [
  {"GIT_CONFIG_COUNT", "1"},
  {"GIT_CONFIG_KEY_0", "http.#{url}.extraheader"},
  {"GIT_CONFIG_VALUE_0", "Authorization: Basic #{auth}"},
  {"GIT_TRACE", nil},
  {"GIT_TRACE_CURL", nil},
  {"GIT_CURL_VERBOSE", nil},
  {"GIT_TRACE_PACKET", nil}
]

git = fn args ->
  {out, code} = System.cmd("git", args, env: env, stderr_to_stdout: true)
  {String.replace(out, [key, auth], "***"), code}
end

fail = fn lines, out ->
  Enum.each(lines, &IO.puts/1)
  IO.write(out)
  System.halt(1)
end

{head, 0} = System.cmd("git", ["rev-parse", "--short", "HEAD"])
head = String.trim(head)

case git.(["push", "--quiet", url, "HEAD:refs/heads/master"]) do
  {_out, 0} ->
    IO.puts("Pushed master #{head} to GitHub.")

  {out, _code} ->
    fail.(
      [
        "FAIL: GitHub refused the push of master #{head}.",
        "Master of GitHub holds a commit that master of Gitea does not hold. CI never force-pushes: find that commit,",
        "and bring it to Gitea, or remove it from GitHub by hand. CI deleted no branch of GitHub."
      ],
      out
    )
end

others =
  case git.(["ls-remote", "--heads", url]) do
    {out, 0} ->
      for line <- String.split(out, "\n", trim: true),
          [_sha, ref] <- [String.split(line, "\t")],
          ref != "refs/heads/master",
          do: ref

    {out, _code} ->
      fail.(["FAIL: CI could not list the branches of GitHub."], out)
  end

if others != [] do
  case git.(["push", "--quiet", url, "--delete" | others]) do
    {_out, 0} ->
      IO.puts("Deleted each other branch of GitHub:")
      Enum.each(others, &IO.puts("  " <> String.replace_prefix(&1, "refs/heads/", "")))

    {out, _code} ->
      fail.(["FAIL: GitHub refused the delete of its other branches."], out)
  end
end
