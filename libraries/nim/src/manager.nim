## Launches many simulations on one trnrund, follows them, and shows them in the terminal.
##
## Nothing runs in the background: `add` with `waitFor` and `wait` refresh every
## `pollMs` while they block, and that is when the display moves. Call `refresh`
## yourself to move it otherwise.

import std/[monotimes, options, os, sequtils, strutils, tables, times]
import ./[daemon, display, settings, simulation]

type
  SimulationError* = object of TrnrunError
    ## A simulation ended with status `ERROR` under `stopOnError`; the message has its fatal logs.

  SimulationManager* = ref object
    ## Owns one trnrund and keeps the latest `Simulation` of every run. Not thread-safe, like `Daemon`.
    daemon*: Daemon ## Usable directly for other commands.
    pollMs*: int ## Time between refreshes while blocking.
    stopOnError*: bool ## Whether a simulation ending with `ERROR` cancels the others and raises.
    display*: Display ## Live terminal display; nil when disabled.
    latest: OrderedTable[int, Simulation] ## By simId, in the order added.

proc failure(sim: Simulation): string =
  ## Describes a failed simulation with its fatal logs, else with the reason and diagnostics it left.
  var lines = @["[" & $sim.simId & "] " & sim.label.get(sim.deckFile) & " failed"]
  for log in sim.logs:
    if log.severity == sevFatal:
      let source =
        if log.unitId.isSome and log.typeId.isSome: " (unit " & $log.unitId.get() & ", type " & $log.typeId.get() & ")"
        else: ""
      lines.add("  Fatal at " & $log.time & " h" & source & ": " & log.message.get(""))
      if log.information.isSome:
        lines.add("    " & log.information.get())
  if lines.len == 1: # It failed to launch, or its log was not watched.
    lines.add("  " & sim.error.get(sim.trnrunMessage.get("no fatal log reported")))
    lines.add(sim.diagnostics.mapIt("    " & it))
  return lines.join("\n")

proc newSimulationManager*(
    workers = 0,
    display = true,
    pollMs = 100,
    stopOnError = false,
    trnrundPath = "",
    trnrunPath = "",
): SimulationManager =
  ## Starts trnrund; `workers`, `trnrundPath` and `trnrunPath` are those of `newDaemon`, and it raises alike.
  ##
  ## `display` shows the simulations live in the terminal. `stopOnError` makes
  ## the first simulation to end with status `ERROR` cancel every other one and
  ## raise `SimulationError`; those that time out or stall do not count.
  return SimulationManager(
    daemon: newDaemon(workers, trnrundPath, trnrunPath),
    pollMs: pollMs,
    stopOnError: stopOnError,
    display: if display: newDisplay() else: nil,
  )

proc simulation*(self: SimulationManager, simId: int): Simulation =
  ## Returns one simulation as of the last refresh, its logs included once finished; `KeyError` if unknown.
  return self.latest[simId]

proc simulations*(self: SimulationManager): seq[Simulation] =
  ## Returns every simulation as of the last refresh, oldest first; logs as for `simulation`.
  return self.latest.values.toSeq

proc cancel*(self: SimulationManager, simIds: varargs[int]) =
  ## Stops queued or running simulations; finished ones are left unchanged.
  ##
  ## The next `refresh` shows them finished with status `CANCELLED`. Raises `RequestError` for an unknown simId.
  for simId in simIds:
    # A collected one is already released, so trnrund no longer knows its simId.
    if simId notin self.latest or not self.latest[simId].isFinished:
      self.daemon.cancel(simId)

proc refresh*(self: SimulationManager) =
  ## Updates every simulation from trnrund once, collects the finished ones, and redraws.
  ##
  ## Under `stopOnError`, raises `SimulationError` if one just ended with status
  ## `ERROR`, after cancelling the others.
  let
    running = self.daemon.simulations({ssRunning})
    finished = self.daemon.simulations({ssFinished}, withLogs = true)
  for sim in running & finished: # In this order: one that finished between the two requests is in both.
    self.latest[sim.simId] = sim
  for sim in finished:
    self.daemon.release(sim.simId)
  if not self.display.isNil:
    self.display.update(running.filterIt(not self.latest[it.simId].isFinished), finished)
  let failed = finished.filterIt(it.trnrunStatus == some(statusError))
  if self.stopOnError and failed.len > 0:
    # Newest first: cancelling a running one starts the next queued.
    let simIds = self.latest.keys.toSeq
    for i in countdown(simIds.high, 0):
      self.cancel(simIds[i])
    raise newException(SimulationError, failed.mapIt(failure(it)).join("\n"))

proc wait*(self: SimulationManager, simIds: openArray[int], until = ssFinished, timeoutMs = 0) =
  ## Blocks until the simulations are at least in state `until`; none given returns after one `refresh`.
  ##
  ## The live lines are erased on return, so the caller can print. One that ends
  ## without starting, such as a cancelled one, counts as past `ssRunning`.
  ## Raises `TrnrunError` if it takes longer than `timeoutMs`, 0 for no limit,
  ## `RequestError` for an unknown simId, and `SimulationError` as for
  ## `refresh`, whether the failed simulation is waited for or not.
  for simId in simIds:
    if simId notin self.latest: # Added through `daemon`.
      self.latest[simId] = self.daemon.simulation(simId)
  let deadline = getMonoTime() + initDuration(milliseconds = timeoutMs)
  defer:
    if not self.display.isNil:
      self.display.clear()
  while true:
    self.refresh()
    if simIds.allIt(self.latest[it].state >= until):
      return
    if timeoutMs > 0 and getMonoTime() >= deadline:
      raise newException(TrnrunError, "Simulations not " & $until & " after " & $timeoutMs & " ms")
    sleep(self.pollMs)

proc wait*(self: SimulationManager, simId: int, until = ssFinished, timeoutMs = 0) =
  ## Waits for one simulation.
  self.wait([simId], until, timeoutMs)

proc wait*(self: SimulationManager, until = ssFinished, timeoutMs = 0) =
  ## Waits for every simulation added.
  self.wait(self.latest.keys.toSeq, until, timeoutMs)

proc add*(
    self: SimulationManager,
    deckFile: string,
    settings = SimulationSettings(),
    label = none(string),
    waitFor = ssQueued,
): int =
  ## Queues a deck as `Daemon.add` does, blocks until it is at least in state `waitFor`, and returns its simId.
  ##
  ## The default returns at once, since trnrund queues it before answering.
  ## While blocking, raises as for `wait`.
  result = self.daemon.add(deckFile, settings, label)
  self.latest[result] = self.daemon.simulation(result)
  if waitFor > ssQueued:
    self.wait(result, until = waitFor)

proc close*(self: SimulationManager) =
  ## Stops trnrund, killing unfinished runs, and erases the live lines; safe to call again.
  self.daemon.close()
  if not self.display.isNil:
    self.display.clear()
