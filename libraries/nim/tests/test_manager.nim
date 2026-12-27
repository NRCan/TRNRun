import std/[options, os, osproc, sequtils, strutils, unittest]

import ../src/[daemon, manager, simulation]
import ./fake_trnrun
import ./junit


const WaitMs = 10_000 ## Longest any fake run may take.

proc startManager(workers = 1, stopOnError = false, display = false): SimulationManager =
  ## Starts the locally built trnrund with this test program as its TRNRun.
  newSimulationManager(
    workers = workers,
    display = display,
    pollMs = 10,
    stopOnError = stopOnError,
    trnrundPath = Trnrund,
    trnrunPath = getAppFilename(),
  )

# Started with `display`, the program plays a client whose output the display test reads.
if commandLineParams() == @["display"]:
  let manager = startManager(display = true)
  discard manager.add(createDeck(), label = some("first"))
  discard manager.add(createDeck("fail"), label = some("second"))
  manager.wait(timeoutMs = WaitMs)
  manager.refresh() # Prints nothing again.
  manager.close()
  removeDir(deckDirectory)
  quit(0)


suite "manager":
  setup:
    # `skip` would still run the test body, so a missing trnrund stops the suite instead.
    require fileExists(Trnrund)

  test "waits for states and collects finished simulations":
    let manager = startManager()
    defer: manager.close()

    let
      gate = createDeck("gate")
      first = manager.add(gate, waitFor = ssRunning)
      second = manager.add(createDeck(), label = some("second"))
    manager.refresh()

    check manager.simulation(first).state == ssRunning
    check manager.simulation(second).state == ssQueued

    writeFile(gate.changeFileExt("go"), "")
    manager.wait(second, timeoutMs = WaitMs)
    manager.wait(timeoutMs = WaitMs)

    check manager.simulations.mapIt(it.simId) == @[first, second]
    check manager.simulations.allIt(it.succeeded == some(true))
    check manager.simulation(second).logs[0].message == some("careful")
    check manager.daemon.simulations().len == 0 # Released once collected.

  test "stops waiting after the timeout":
    let manager = startManager()
    defer: manager.close()

    let simId = manager.add(createDeck("gate"))

    try:
      manager.wait(simId, timeoutMs = 1)
      fail()
    except TrnrunError as error:
      check error.msg.contains("not FINISHED after 1 ms")

  test "cancels a queued simulation, which counts as past running":
    let manager = startManager()
    defer: manager.close()

    discard manager.add(createDeck("gate"), waitFor = ssRunning)
    let queued = manager.add(createDeck())
    manager.cancel(queued)
    manager.wait(queued, until = ssRunning, timeoutMs = WaitMs)

    check manager.simulation(queued).trnrunStatus == some(statusCancelled)
    check manager.simulation(queued).startedAt.isNone
    manager.cancel(queued) # Already released: left unchanged, no RequestError.

  test "waits on a simulation added through the daemon, not on an unknown one":
    let manager = startManager()
    defer: manager.close()

    let simId = manager.daemon.add(createDeck())
    manager.wait(simId, timeoutMs = WaitMs)

    check manager.simulation(simId).succeeded == some(true)
    expect RequestError:
      manager.wait(999, timeoutMs = WaitMs)

  test "stopOnError raises the fatal log and cancels the rest":
    let manager = startManager(workers = 2, stopOnError = true)
    defer: manager.close()

    let
      running = manager.add(createDeck("gate"), waitFor = ssRunning)
      failed = manager.add(createDeck("fail"), label = some("broken"))
      queued = [manager.add(createDeck("gate")), manager.add(createDeck("gate"))]

    try:
      manager.wait(timeoutMs = WaitMs)
      fail()
    except SimulationError as error:
      check error.msg == "[" & $failed & "] broken failed\n  Fatal at 5.0 h (unit 7, type 56): bad\n    why"
    manager.wait(timeoutMs = WaitMs) # Raised once: this only collects the cancelled ones.

    for simId in [running, queued[0], queued[1]]:
      check manager.simulation(simId).trnrunStatus == some(statusCancelled)
    check manager.simulation(queued[1]).startedAt.isNone # Cancelled before a freed worker could start it.

  test "stopOnError raises what a crashed runner left":
    let manager = startManager(stopOnError = true)
    defer: manager.close()

    try:
      discard manager.add(createDeck("crash"), waitFor = ssFinished)
      fail()
    except SimulationError as error:
      check error.msg.endsWith("\n    Error: boom")

  test "a failure leaves the others going by default":
    let manager = startManager()
    defer: manager.close()

    discard manager.add(createDeck("fail"))
    discard manager.add(createDeck())
    manager.wait(timeoutMs = WaitMs)

    check manager.simulations.mapIt(it.succeeded.get()) == @[false, true]

  test "waits on a list, and an empty one does not mean every simulation":
    let manager = startManager()
    defer: manager.close()

    let
      first = manager.add(createDeck())
      second = manager.add(createDeck())
      gate = manager.add(createDeck("gate"))
    manager.wait([first, second], timeoutMs = WaitMs)
    manager.wait(newSeq[int](), timeoutMs = WaitMs)

    check manager.simulation(first).isFinished
    check manager.simulation(second).isFinished
    check not manager.simulation(gate).isFinished

  test "prints each finished simulation once, without ANSI codes, when piped":
    let (output, code) = execCmdEx(quoteShellCommand([getAppFilename(), "display"]))
    let lines = output.strip().splitLines()

    check code == 0
    require lines.len == 2
    check lines[0].startsWith("[1] first ")
    check "Status: DONE " in lines[0]
    check lines[1].startsWith("[2] second ")
    check "Status: ERROR " in lines[1]
    check "\e" notin output

  test "waits on nothing, and closes twice":
    let manager = startManager()

    manager.wait()
    manager.close()
    manager.close()

removeDir(deckDirectory)
