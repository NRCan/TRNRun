## Runs one deck with `Daemon` and waits for it to finish.

import std/[os, strformat]
import ../src/trnrun

const Deck = currentSourcePath.parentDir / "../../../decks/slow_wo_plot_w_tracking.dck"

let settings = SimulationSettings(trnexePath: some(r"C:\TRNSYS18\Exe\TrnEXE64.exe"), watchTmp: some(true))
let daemon = newDaemon(workers = 1)
let sim = daemon.wait(daemon.add(Deck, settings))
echo &"{sim.trnrunStatus.get()}: succeeded={sim.succeeded.get()}, {sim.logs.len} log entries"
