import std/[json, options, os, unittest]

import ../src/[settings, simulation]
import ./junit


suite "simulation settings":
  test "passes nothing by default":
    check SimulationSettings().toTrnrunOptions() == newJObject()

  test "passes only the fields that are set":
    let settings = SimulationSettings(
      detectTimeout: some(5_000),
      clean: some(false),
      severity: some(sevFatal),
    )

    check settings.toTrnrunOptions() == %*{
      "detectTimeout": 5_000,
      "clean": false,
      "severity": "Fatal",
    }

  test "maps every GUI visibility mode to its TRNRun value":
    let cases = [
      (visibility: guiKeepOpen, expected: "keep"),
      (visibility: guiAutoClose, expected: "auto"),
      (visibility: guiMinimized, expected: "min"),
      (visibility: guiMinimizedAuto, expected: "minAuto"),
      (visibility: guiHidden, expected: "hidden"),
    ]

    for testCase in cases:
      checkpoint("visibility: " & $testCase.visibility)
      let settings = SimulationSettings(guiVisibility: some(testCase.visibility))
      check settings.toTrnrunOptions() == %*{"guiVisibility": testCase.expected}

  test "makes a relative trnexePath absolute":
    let
      executable = getAppFilename()
      previousDirectory = getCurrentDir()
    setCurrentDir(executable.parentDir())
    defer: setCurrentDir(previousDirectory)

    let settings = SimulationSettings(trnexePath: some(executable.extractFilename()))

    check settings.toTrnrunOptions() == %*{"trnexePath": executable}

  test "rejects a trnexePath that does not exist":
    let settings = SimulationSettings(trnexePath: some(getAppFilename() & ".missing"))

    expect IOError:
      discard settings.toTrnrunOptions()
