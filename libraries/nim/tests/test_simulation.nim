import std/[json, options, unittest]

import ../src/simulation
import ./junit


proc finishedSimulation(): JsonNode =
  ## Returns a finished simulation object as trnrund sends it.
  %*{
    "simId": 1,
    "label": "building-a",
    "state": "FINISHED",
    "trnrunStatus": "DONE",
    "trnrunMessage": "",
    "percent": 1.0,
    "simTime": 8760.0,
    "elapsedMs": 5321.0,
    "etaMs": 0.0,
    "notices": 2,
    "warnings": 1,
    "fatals": 0,
    "succeeded": true,
    "exitCode": 0,
    "error": nil,
    "submittedAt": "2026-10-22T14:03:12.345Z",
    "startedAt": "2026-10-22T14:03:12.351Z",
    "finishedAt": "2026-10-22T14:03:17.702Z",
    "deckFile": r"C:\models\building-a.dck",
    "trnrunOptions": {"guiVisibility": "min"},
    "startTime": 0.0,
    "stopTime": 8760.0,
    "timeStep": 1.0,
    "setting": {"guiVisibility": "minimized"},
    "logs": [
      {
        "severity": "Warning",
        "time": 12.0,
        "unitId": 5,
        "typeId": 56,
        "messageCode": nil,
        "message": "careful",
        "information": nil,
      },
    ],
    "diagnostics": ["[Monitor] odd"],
  }


suite "simulation parsing":
  test "parses every field":
    check parseSimulation(finishedSimulation()) == Simulation(
      simId: 1,
      label: some("building-a"),
      state: ssFinished,
      trnrunStatus: some(statusDone),
      trnrunMessage: some(""),
      percent: some(1.0),
      simTime: some(8760.0),
      elapsedMs: some(5321.0),
      etaMs: some(0.0),
      notices: 2,
      warnings: 1,
      fatals: 0,
      succeeded: some(true),
      exitCode: some(0),
      error: none(string),
      submittedAt: some("2026-10-22T14:03:12.345Z"),
      startedAt: some("2026-10-22T14:03:12.351Z"),
      finishedAt: some("2026-10-22T14:03:17.702Z"),
      deckFile: r"C:\models\building-a.dck",
      trnrunOptions: %*{"guiVisibility": "min"},
      startTime: some(0.0),
      stopTime: some(8760.0),
      timeStep: some(1.0),
      setting: some(%*{"guiVisibility": "minimized"}),
      logs: @[
        LogEvent(
          severity: sevWarning,
          time: 12.0,
          unitId: some(5),
          typeId: some(56),
          message: some("careful"),
        ),
      ],
      diagnostics: @["[Monitor] odd"],
    )

  test "keeps values not reported yet as none":
    let node = finishedSimulation()
    node["state"] = %"QUEUED"
    for name in ["trnrunStatus", "percent", "succeeded", "startedAt", "finishedAt"]:
      node[name] = newJNull()

    let simulation = parseSimulation(node)

    check simulation.state == ssQueued
    check simulation.trnrunStatus.isNone
    check simulation.percent.isNone
    check simulation.succeeded.isNone
    check simulation.startedAt.isNone
    check simulation.finishedAt.isNone

  test "accepts missing logs without changing the input":
    let node = finishedSimulation()
    node.delete("logs")

    check parseSimulation(node).logs.len == 0
    check not node.hasKey("logs")

  test "rejects a missing field":
    let node = finishedSimulation()
    node.delete("simId")

    expect KeyError:
      discard parseSimulation(node)

  test "rejects an unknown state, status or severity":
    let
      badState = finishedSimulation()
      badStatus = finishedSimulation()
      badSeverity = finishedSimulation()
    badState["state"] = %"DONE"
    badStatus["trnrunStatus"] = %"NOPE"
    badSeverity["logs"][0]["severity"] = %"Bad"

    for node in [badState, badStatus, badSeverity]:
      checkpoint($node)
      expect ValueError:
        discard parseSimulation(node)

  test "is finished only in the FINISHED state":
    for state in SimulationState:
      checkpoint("state: " & $state)
      check Simulation(state: state).isFinished == (state == ssFinished)
