## Runs one deck with `SimulationManager`, with live progress in the terminal.

import std/os
import ../src/trnrun

const
  MasterDeck = currentSourcePath.parentDir / "../../../decks/slow_wo_plot_w_tracking.dck"
  RunsDir = currentSourcePath.parentDir / "runs"

# The deck has Type3830, which watchTmp needs to report progress.
let settings = SimulationSettings(watchTmp: some(true))

# Run a copy: TRNSYS writes its outputs beside the deck.
createDir(RunsDir)
let deck = RunsDir / MasterDeck.extractFilename
copyFile(MasterDeck, deck)

let manager = newSimulationManager(workers = 1)
let simId = manager.add(deck, settings)
manager.wait(simId)
