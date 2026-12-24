## Talks to trnrund: one JSON request line in, one JSON response line out.
##
## Every proc mirrors one trnrund command, except `wait`, which polls. `request`
## sends any raw request and returns the raw response; see trnrund's README for
## each command.
##
## Without explicit paths, `newDaemon` runs the trnrun and trnrund release
## matching this library's `Version`, downloaded once into the user's cache.

import std/[json, monotimes, options, os, osproc, sequtils, streams, strutils, times]
import ./[executables, settings, simulation]

export executables.TrnrunError

const CloseWaitMs = 10_000 ## Time trnrund gets to exit once stdin closes, before it is killed.

type
  RequestError* = object of TrnrunError
    ## trnrund refused a request, such as a missing deck or an unknown simId.

  DaemonExitedError* = object of TrnrunError
    ## trnrund stopped answering: it was closed, crashed, or failed to start.

  Daemon* = ref object
    ## A running trnrund. Not thread-safe: share one across threads only behind a lock.
    process: Process
    closed: bool

# Requests
proc exitMessage(self: Daemon): string =
  ## Explains why trnrund stopped answering, once its stdout ended.
  try:
    let code = self.process.waitForExit(CloseWaitMs)
    if code == -1:
      return "trnrund closed its output but did not exit"
    let stderr = self.process.errorStream.readAll().strip()
    return "trnrund exited with code " & $code & (if stderr.len > 0: ": " & stderr else: "")
  except CatchableError as error:
    return "trnrund stopped answering: " & error.msg

proc request*(self: Daemon, request: JsonNode): JsonNode =
  ## Sends one raw request, such as `%*{"cmd": "ready"}`, and returns its response, its `ok` true.
  ##
  ## Raises `RequestError` if trnrund refuses it, `DaemonExitedError` if trnrund stopped answering,
  ## and `TrnrunError` if its response is not valid JSON with `ok`.
  if self.closed:
    raise newException(DaemonExitedError, "trnrund was closed")
  var line = ""
  try:
    self.process.inputStream.writeLine($request)
    self.process.inputStream.flush()
    # shortcut: Stream.readLine reads one byte per OS call, 0.8 s for 20k logs; buffer reads if withLogs polling gets slow.
    if not self.process.outputStream.readLine(line):
      line = ""
  except IOError, OSError: # Broken pipe: trnrund has exited.
    line = ""
  if line.len == 0:
    raise newException(DaemonExitedError, self.exitMessage())
  let response =
    try: parseJson(line)
    except CatchableError: nil
  if response.isNil or response{"ok"}.isNil:
    raise newException(TrnrunError, "trnrund sent an invalid response: " & line)
  if not response{"ok"}.getBool():
    raise newException(RequestError, response{"error"}.getStr())
  return response

template parsing(response: JsonNode, body: untyped): untyped =
  ## Evaluates `body`, raising `TrnrunError` if `response` lacks a field it reads or holds a bad value.
  try:
    body
  except KeyError, ValueError:
    raise newException(TrnrunError, "trnrund sent an invalid response: " & $response)

# Public API
proc close*(self: Daemon) =
  ## Closes stdin, so trnrund cancels its runs and exits, and waits for it; safe to call again.
  if self.closed:
    return
  self.closed = true
  try:
    self.process.inputStream.close()
    if self.process.waitForExit(CloseWaitMs) == -1:
      self.process.kill()
      discard self.process.waitForExit()
    self.process.close()
  except CatchableError: # Runs in `defer`, so it must not raise; a failure here means trnrund already exited.
    discard

proc newDaemon*(workers = 0, trnrundPath = "", trnrunPath = ""): Daemon =
  ## Starts trnrund and checks it answers; it stops when this program exits, or sooner with `close`.
  ##
  ## `workers` is how many simulations run at once, 0 for trnrund's default,
  ## the CPU count minus one. `trnrundPath` and `trnrunPath` default to the
  ## release executables, see `releaseExe`. Raises `DaemonExitedError` if
  ## trnrund cannot start or refuses to, such as for a missing `trnrunPath`.
  var args = @["--trnrun:" & (if trnrunPath.len > 0: trnrunPath else: releaseExe("trnrun"))]
  if workers != 0:
    args.add("--workers:" & $workers)
  let exe = if trnrundPath.len > 0: trnrundPath else: releaseExe("trnrund")
  let process =
    try: startProcess(exe, args = args, options = {poDaemon})
    except OSError, IOError:
      raise newException(DaemonExitedError, "Cannot start " & exe & ": " & getCurrentExceptionMsg())
  result = Daemon(process: process)
  try:
    discard result.request(%*{"cmd": "ready"})
  except TrnrunError:
    result.close()
    raise

proc add*(
    self: Daemon,
    deckFile: string,
    settings = SimulationSettings(),
    label = none(string),
): int =
  ## Queues a deck and returns its simId; a relative `deckFile` resolves from the working directory.
  ##
  ## Raises `RequestError` if trnrund refuses the deck, and `IOError` if
  ## `settings.trnexePath` does not exist.
  let request = %*{
    "cmd": "add",
    "deckFile": absolutePath(deckFile),
    "trnrunOptions": settings.toTrnrunOptions(),
  }
  if label.isSome:
    request["label"] = %label.get()
  let response = self.request(request)
  return parsing(response, response["simId"].getInt())

proc simulation*(self: Daemon, simId: int, withLogs = false): Simulation =
  ## Returns one simulation, without `logs` unless `withLogs`; `RequestError` if unknown or released.
  let request = %*{"cmd": "simulation", "simId": simId, "withLogs": withLogs}
  let response = self.request(request)
  return parsing(response, parseSimulation(response["simulation"]))

proc simulations*(
    self: Daemon,
    states = {SimulationState.low .. SimulationState.high},
    withLogs = false,
): seq[Simulation] =
  ## Returns every unreleased simulation in one of `states`, oldest first; logs as for `simulation`.
  let request = %*{"cmd": "simulations", "state": states.toSeq, "withLogs": withLogs}
  let response = self.request(request)
  return parsing(response, response["simulations"].getElems().mapIt(parseSimulation(it)))

proc wait*(self: Daemon, simId: int, until = ssFinished, timeoutMs = 0): Simulation =
  ## Blocks until the simulation is at least in state `until` and returns it with its logs so far.
  ##
  ## One that ends without starting, such as a cancelled one, counts as past `ssRunning`.
  ## Raises `TrnrunError` if it takes longer than `timeoutMs`, 0 for no limit; the
  ## simulation itself keeps going. Raises otherwise as for `simulation`.
  let deadline = getMonoTime() + initDuration(milliseconds = timeoutMs)
  while self.simulation(simId).state < until:
    if timeoutMs > 0 and getMonoTime() >= deadline:
      raise newException(TrnrunError, "Simulation " & $simId & " not " & $until & " after " & $timeoutMs & " ms")
    sleep(100)
  return self.simulation(simId, withLogs = true)

proc wait*(self: Daemon, simId: int, until: static string, timeoutMs = 0): Simulation =
  ## Waits with `until` as text, such as `"RUNNING"`; an unknown state does not compile.
  const state = parseEnum[SimulationState](until)
  return self.wait(simId, state, timeoutMs)

proc cancel*(self: Daemon, simId: int) =
  ## Stops a queued or running simulation; one already finished is left unchanged.
  discard self.request(%*{"cmd": "cancel", "simId": simId})

proc release*(self: Daemon, simId: int) =
  ## Forgets a finished simulation and its logs; `RequestError` if it has not finished.
  discard self.request(%*{"cmd": "release", "simId": simId})
