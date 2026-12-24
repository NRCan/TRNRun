## Runs TRNSYS simulations through trnrund.
##
## Re-exports the whole package: `manager` launches many simulations, waits for
## them and shows them with `display`; `daemon` is the thin client under it, one
## proc per trnrund command; `settings` holds the TRNRun options of a
## simulation, `simulation` is what trnrund reports back, and `executables`
## downloads the matching trnrun and trnrund.
##
## ```nim
## import trnrun
##
## let manager = newSimulationManager()
## for deck in ["a.dck", "b.dck"]:
##   discard manager.add(deck, SimulationSettings(watchTmp: some(true)))
## manager.wait()
## for sim in manager.simulations:
##   echo sim.deckFile, ": ", sim.succeeded.get()
## ```

import std/options
import ./[daemon, display, executables, manager, settings, simulation]

export options, daemon, executables, manager, settings, simulation
export display except frame
