## Runs TRNSYS simulations through trnrund.
##
## Re-exports the whole package: `daemon` talks to trnrund, `settings` holds the
## TRNRun options of a simulation, `simulation` is what trnrund reports back, and
## `executables` downloads the matching trnrun and trnrund.
##
## ```nim
## import trnrun
##
## let daemon = newDaemon()
## var simIds: seq[int]
## for deck in ["a.dck", "b.dck"]:
##   simIds.add(daemon.add(deck, SimulationSettings(watchTmp: some(true))))
## for simId in simIds:
##   let sim = daemon.wait(simId)
##   echo sim.deckFile, ": ", sim.succeeded.get()
## ```

import std/options
import ./[daemon, executables, settings, simulation]

export options, daemon, executables, settings, simulation
