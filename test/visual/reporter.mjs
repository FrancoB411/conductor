// The reporter of test/visual/ (conductor#406). No picture goes into a log: a picture that differs from its baseline, or
// that has no baseline, is one line that names the baseline file and the count of pixels that differ. The reporter
// copies the pictures of each failed test (the new picture, its baseline and their diff) into out/pictures/, which
// CI keeps as an artifact of its run. Each Playwright run empties out/results/, and `mix test --only e2e` starts many
// runs, so out/pictures/ keeps the pictures of all of them; `mix test` never empties it. PICTURES=<folder> puts them in
// another folder, as the scenarios of conductor#406 do, so their own failures never reach the artifact of CI.
//
// Each passed test prints the line of Playwright's list reporter, `✓  <n> [<project>] › <file>:<line>:<column> › <title>
// (<time>)`, which the Elixir tests of test/ read, and the run ends with the line `<n> passed`.
import { copyFileSync, mkdirSync } from "node:fs"
import { basename, join, relative } from "node:path"
import { fileURLToPath } from "node:url"

const here = fileURLToPath(new URL(".", import.meta.url))
const repo = join(here, "../..")
export const pictures = process.env.PICTURES || join(here, "out/pictures")

// Playwright colors its messages; a log line holds plain text only.
const plain = (text) => text.replace(/\u001b\[[0-9;]*m/g, "")

// The line of one error: a picture error names its baseline, another error keeps its message with no call log.
export function describe(message, attachments) {
  const text = plain(message ?? "")
  const missing = text.match(/A snapshot doesn't exist at (\S+?), writing actual/)
  if (missing) return `${relative(repo, missing[1])}: no baseline; the run wrote it`

  const pixels = text.match(/(\d+) pixels \(ratio [\d.]+ of all image pixels\) are different/)
  if (pixels) {
    const name = text.match(/Snapshot: (\S+)\.png/)?.[1]
    const expected =
      attachments.find((a) => name && a.name === `${name}-expected.png`) ??
      attachments.find((a) => a.name.endsWith("-expected.png"))
    const file = expected?.path ? relative(repo, expected.path) : `${name}.png`
    return `${file}: ${pixels[1]} pixels differ`
  }

  return text.split("\nCall log:")[0].trim()
}

export default class Reporter {
  printsToStdio() {
    return true
  }

  onBegin() {
    this.count = 0
    this.passed = 0
    this.failed = 0
  }

  onTestEnd(test, result) {
    this.count += 1
    const where = `[${test.parent.project()?.name}] › ${relative(here, test.location.file)}:${test.location.line}:${test.location.column} › ${test.title}`

    if (result.status === "passed" || result.status === "skipped") {
      if (result.status === "passed") this.passed += 1
      console.log(`  ✓  ${this.count} ${where} (${result.duration}ms)`)
      return
    }

    this.failed += 1
    const lines = result.errors.map((error) => describe(error.message, result.attachments))
    console.log(`  ✘  ${this.count} ${where}: ${lines.join("; ") || result.status}`)
    keep(test, result.attachments)
  }

  onError(error) {
    console.log(`  ✘  ${describe(error.message, [])}`)
  }

  onEnd(result) {
    console.log(`  ${this.passed} passed`)
    if (this.failed > 0) console.log(`  ${this.failed} failed; the pictures are in ${relative(repo, pictures)}/`)
    if (result.status !== "passed" && this.failed === 0) console.log(`  the run ended: ${result.status}`)
  }
}

// The pictures of a failed test, named by the project, so the pictures of two widths never meet.
function keep(test, attachments) {
  const project = test.parent.project()?.name ?? "run"
  for (const { path } of attachments) {
    if (!path?.endsWith(".png")) continue
    mkdirSync(pictures, { recursive: true })
    const name = basename(path)
    copyFileSync(path, join(pictures, name.includes(project) ? name : name.replace(/\.png$/, `-${project}.png`)))
  }
}
