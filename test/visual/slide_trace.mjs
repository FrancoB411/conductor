// The work of one slide of the side menu in a Chromium trace (conductor#383, conductor#629). The renderer's main thread
// is the thread that holds the mark "press". The slide runs from "press" to "slide-end", and its second frame starts at
// "slide-frame-2". The reader counts work: each task over 50 ms from the press to the end, and each layout from the
// second frame to the end. The first frame may lay out once: the spacer beside a wide column comes back at the start
// of an open. It never reads the length of the slide: a busy CI runner makes a slide slow, not slow code.
//
// test/visual/side_menu.spec.mjs reads each real slide with it. The feature tests run it on a made-up trace:
// `node slide_trace.mjs <trace.json>` prints the work as one JSON line.
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"

// `events` is the traceEvents list of a trace. The result: whether the trace holds the three marks, the length in ms of
// each task over 50 ms, and the count of layouts.
export function slideWork(events) {
  const main = events.find((e) => e.name === "thread_name" && e.args?.name === "CrRendererMain" &&
    events.some((m) => m.pid === e.pid && m.name === "press"))
  if (!main) return { marks: false, longTasks: [], layouts: 0 }

  const mark = (name) => events.find((e) => e.name === name && e.pid === main.pid)?.ts
  const [press, frame2, end] = ["press", "slide-frame-2", "slide-end"].map(mark)
  if (![press, frame2, end].every(Boolean)) return { marks: false, longTasks: [], layouts: 0 }

  const onMain = events.filter((e) => e.pid === main.pid && e.tid === main.tid)
  const longTasks = onMain
    .filter((e) => e.name === "RunTask" && e.ts >= press && e.ts <= end && e.dur > 50_000)
    .map((e) => e.dur / 1000)
  const layouts = onMain.filter((e) => e.name === "Layout" && e.ts > frame2 && e.ts < end).length
  return { marks: true, longTasks, layouts }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const trace = JSON.parse(readFileSync(process.argv[2], "utf8"))
  console.log(JSON.stringify(slideWork(trace.traceEvents)))
}
