import std/[options, strutils, unittest]

import ../src/[display, simulation]
import ./junit


suite "display":
  test "shows placeholders before anything is reported":
    let line = render(Simulation(simId: 1, deckFile: "a.dck"))

    check line.startsWith("[1] a.dck ")
    check "Status: QUEUED " in line
    check "Elapsed: --:--:-- | ETA: --:--:--" in line
    check ("[" & "-".repeat(20) & "] - / -") in line

  test "shows reported progress":
    let line = render(Simulation(
      simId: 7,
      state: ssRunning,
      trnrunStatus: some(statusRunning),
      percent: some(0.5),
      simTime: some(4380.0),
      stopTime: some(8760.0),
      elapsedMs: some(3_725_000.0),
      etaMs: some(-5.0),
      warnings: 2,
    ))

    check "Status: RUNNING " in line
    check "Logs: N:0 W:2 F:0 " in line
    check "Elapsed: 01:02:05 | ETA: 00:00:00" in line # A negative estimate is clamped.
    check ("[" & "#".repeat(10) & "-".repeat(10) & "]  4,380 /  8,760 (50%)") in line

  test "shows wall-clock elapsed time without progress":
    let sim = Simulation(
      startedAt: some("2026-10-22T14:03:12.000Z"),
      finishedAt: some("2026-10-22T14:04:17.345Z"),
    )

    check "Elapsed: 00:01:05" in render(sim)

  test "keeps the end of a long name and bounds the bar":
    let sim = Simulation(simId: 1, deckFile: "é".repeat(40) & "/end.dck", percent: some(1.5))

    check render(sim).startsWith("[1] …" & "é".repeat(23) & "/end.dck |")
    check ("[" & "#".repeat(20) & "]") in render(sim)
    check render(Simulation(simId: 1, deckFile: "a.dck", label: some("mine"))).startsWith("[1] mine ")

  test "colours final statuses only":
    check "\e[32mDONE" in render(Simulation(trnrunStatus: some(statusDone)), color = true)
    check "\e[31mERROR" in render(Simulation(trnrunStatus: some(statusError)), color = true)
    check "\e[31mDONE" in render(Simulation(trnrunStatus: some(statusDone), succeeded: some(false)), color = true)
    check "\e" notin render(Simulation(trnrunStatus: some(statusRunning)), color = true)
    check "\e" notin render(Simulation(trnrunStatus: some(statusDone)))

  test "overwrites the live lines in place, only when they change":
    var shown: seq[string]

    check frame(shown, ["a", "b"], [], 80, 25) == "\e[?25la\e[K\nb\e[K\n\e[J"
    check frame(shown, ["a", "b"], [], 80, 25) == ""
    check frame(shown, ["a", "c"], [], 80, 25) == "\e[2Fa\e[K\nc\e[K\n\e[J"
    check frame(shown, [], [], 80, 25) == "\e[2F\e[J\e[?25h"

  test "prints finished lines above the live ones":
    var shown = @["a", "b"]

    check frame(shown, ["b"], ["a done"], 80, 25) == "\e[2F\e[Ja done\nb\e[K\n\e[J"
    check shown == @["b"]

  test "counts every row of a wrapped line, and keeps the end of a full one":
    var shown = @["x".repeat(10), "x".repeat(11)]

    check frame(shown, ["y".repeat(10)], [], 10, 25) == "\e[3F" & "y".repeat(10) & "\n\e[J"

  test "counts the live lines that do not fit":
    var shown: seq[string]

    discard frame(shown, ["a", "b", "c", "d"], [], 80, 4)
    check shown == @["a", "b", "… and 2 more running"]
