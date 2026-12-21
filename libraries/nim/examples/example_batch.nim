## Runs copies of a deck, several at a time, printing progress every second and each result as it finishes.

import std/[os, strformat]
import ../src/trnrun

const
  Workers = 4
  Copies = 10
  MasterDeck = currentSourcePath.parentDir / "../../../decks/slow_wo_plot_w_tracking.dck"
  RunsDir = currentSourcePath.parentDir / "runs"

# The deck has Type3830, which watchTmp needs to report progress.
let settings = SimulationSettings(trnexePath: some(r"C:\TRNSYS18\Exe\TrnEXE64.exe"), watchTmp: some(true))
let daemon = newDaemon(workers = Workers)

# One copy per run: TRNSYS writes its outputs beside the deck, under its name, so concurrent runs need distinct decks.
createDir(RunsDir)
for i in 1..Copies:
  let name = &"{MasterDeck.splitFile.name}_{i:03}"
  let deck = RunsDir / name & ".dck"
  copyFile(MasterDeck, deck)
  discard daemon.add(deck, settings, label = some(name))

echo &"Running {Copies} decks, {Workers} at a time"

# Each finished run is released once reported, so every poll returns only the newly finished ones, logs included.
var finished, failed = 0
while finished < Copies:
  sleep(1000)
  for sim in daemon.simulations({ssRunning}):
    echo &"  {sim.label.get()}: {int(sim.percent.get(0.0) * 100)}%, ETA {int(sim.etaMs.get(0.0) / 1000)} s"

  for sim in daemon.simulations({ssFinished}, withLogs = true):
    inc finished
    if sim.succeeded.get():
      echo &"[{finished}/{Copies}] {sim.label.get()}: ok"
    else:
      inc failed
      echo &"[{finished}/{Copies}] {sim.label.get()}: FAILED ({sim.trnrunStatus.get(statusError)}) {sim.error.get(sim.trnrunMessage.get(\"\"))}"
      for log in sim.logs:
        if log.severity == sevFatal:
          echo &"  at {log.time} h: {log.message.get(\"\")}"
    daemon.release(sim.simId)

echo &"{Copies - failed} succeeded, {failed} failed"
quit(if failed == 0: 0 else: 1)
