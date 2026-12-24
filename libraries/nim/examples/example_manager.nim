## Runs copies of a deck, several at a time, with live progress in the terminal.

import std/[os, strformat]
import ../src/trnrun

const
  Copies = 10
  MasterDeck = currentSourcePath.parentDir / "../../../decks/slow_wo_plot_w_tracking.dck"
  RunsDir = currentSourcePath.parentDir / "runs"

# The deck has Type3830, which watchTmp needs to report progress.
let settings = SimulationSettings(
  trnexePath: some(r"C:\TRNSYS18\Exe\TrnEXE64.exe"),
  watchTmp: some(true),
)
let manager = newSimulationManager(workers = 5, stopOnError = true)

# One copy per run: TRNSYS writes its outputs beside the deck, under its name, so concurrent runs need distinct decks.
createDir(RunsDir)
for i in 1..Copies:
  let deck = RunsDir / &"{MasterDeck.splitFile.name}_{i:03}.dck"
  copyFile(MasterDeck, deck)
  discard manager.add(deck, settings)
manager.wait() # Raises SimulationError with the fatal log if one fails, after cancelling the others.

var succeeded = 0
for sim in manager.simulations:
  if sim.succeeded.get():
    inc succeeded
echo &"{succeeded}/{Copies} succeeded"
