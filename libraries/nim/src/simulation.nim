## Defines one simulation as trnrund reports it: its lifecycle, TRNRun status, and TRNSYS logs.
##
## Field names are trnrund's own, so `parseSimulation` is `std/json.to`.
## Timestamps stay trnrund's UTC ISO 8601 text, such as `2026-10-09T14:03:12.345Z`,
## which sorts chronologically.

import std/[json, options]

type
  SimulationState* = enum
    ## Daemon lifecycle, in order; a simulation that never starts goes straight to `FINISHED`.
    ssQueued = "QUEUED"
    ssRunning = "RUNNING"
    ssFinished = "FINISHED"

  SimulationStatus* = enum
    ## Lifecycle states reported by TRNRun.
    statusPending = "PENDING"
    statusLaunching = "LAUNCHING"
    statusRunning = "RUNNING"
    statusDone = "DONE"
    statusCancelled = "CANCELLED"
    statusError = "ERROR"
    statusTimeout = "TIMEOUT"
    statusStalled = "STALLED"

  LogSeverity* = enum
    ## Severity of a TRNSYS log entry.
    sevNotice = "Notice"
    sevWarning = "Warning"
    sevFatal = "Fatal"

  LogEvent* = object
    ## One TRNSYS log entry; the optional fields are none unless TRNSYS attached them.
    severity*: LogSeverity
    time*: float ## In simulated hours.
    unitId*: Option[int]
    typeId*: Option[int]
    messageCode*: Option[int]
    message*: Option[string]
    information*: Option[string]

  Simulation* = object
    ## One simulation as trnrund reported it; a field is none where trnrund sent `null`.
    simId*: int ## Assigned by the daemon; never reused.
    label*: Option[string]
    state*: SimulationState
    trnrunStatus*: Option[SimulationStatus] ## Can be `DONE` before `state` is `FINISHED`.
    trnrunMessage*: Option[string]
    percent*: Option[float] ## Completion from 0 to 1.
    simTime*: Option[float] ## In simulated hours.
    elapsedMs*: Option[float]
    etaMs*: Option[float]
    notices*: int
    warnings*: int
    fatals*: int
    succeeded*: Option[bool] ## Finished with `DONE`, exit code 0 and no error.
    exitCode*: Option[int]
    error*: Option[string] ## Why the daemon failed or cancelled it.
    submittedAt*: Option[string]
    startedAt*: Option[string] ## Stays none for a simulation that never started.
    finishedAt*: Option[string]
    deckFile*: string ## Absolute deck path.
    trnrunOptions*: JsonNode ## Options it was added with, keyed by TRNRun's names.
    startTime*: Option[float] ## In simulated hours, like `stopTime` and `timeStep`.
    stopTime*: Option[float]
    timeStep*: Option[float]
    setting*: Option[JsonNode] ## Settings TRNRun applied, its defaults included.
    logs*: seq[LogEvent] ## Oldest first; empty unless requested.
    diagnostics*: seq[string] ## TRNRun's latest 50 output lines that are not events, such as a crash trace, oldest first.

func isFinished*(self: Simulation): bool =
  ## Returns true once the daemon finished the simulation; its logs are then complete.
  return self.state == ssFinished

proc parseSimulation*(node: JsonNode): Simulation =
  ## Parses a simulation object of a trnrund response; `logs` may be absent.
  ##
  ## Raises `KeyError` if a field is missing or of the wrong kind, and
  ## `ValueError` if a state, status or severity is unknown.
  var node = node
  if not node.hasKey("logs"):
    node = node.copy()
    node["logs"] = newJArray()
  # std/json's `to` leaves a temporary uninitialized for the `JsonNode` field, which strict Uninit rejects.
  {.push warning[Uninit]: off.}
  result = node.to(Simulation)
  {.pop.}
