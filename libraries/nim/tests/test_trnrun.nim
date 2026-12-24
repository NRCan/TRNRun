import std/[os, strutils, unittest]

import ../src/trnrun
import ./junit


suite "trnrun package":
  test "exports the manager, daemon, settings, simulation and std/options names":
    check declared(SimulationManager)
    check declared(Daemon)
    check declared(newDaemon)
    check declared(TrnrunError)
    check declared(SimulationSettings)
    check declared(GuiVisibility)
    check declared(Simulation)
    check declared(SimulationState)
    check declared(some)

  test "Version matches the package version":
    let nimbleFile = currentSourcePath().parentDir() / "../trnrun.nimble"

    check ("version = \"" & Version & "\"") in readFile(nimbleFile)
