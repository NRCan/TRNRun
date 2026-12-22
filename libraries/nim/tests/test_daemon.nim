import std/[json, options, os, strutils, unittest]

import ../src/[daemon, settings, simulation]
import ./fake_trnrun
import ./junit


const WaitMs = 10_000 ## Longest any fake run may take.

proc startDaemon(): Daemon =
  ## Starts the locally built trnrund with this test program as its TRNRun.
  newDaemon(workers = 1, trnrundPath = Trnrund, trnrunPath = getAppFilename())


suite "daemon":
  setup:
    # `skip` would still run the test body, so a missing trnrund stops the suite instead.
    require fileExists(Trnrund)

  test "runs a deck to the end":
    let daemon = startDaemon()
    defer: daemon.close()

    let
      simId = daemon.add(createDeck(), label = some("one"))
      simulation = daemon.wait(simId, timeoutMs = WaitMs)

    check simulation.simId == simId
    check simulation.label == some("one")
    check simulation.isFinished
    check simulation.succeeded == some(true)
    check simulation.exitCode == some(0)
    check simulation.trnrunStatus == some(statusDone)
    check simulation.percent == some(1.0)
    check simulation.stopTime == some(10.0)
    check simulation.warnings == 1
    check simulation.logs == @[
      LogEvent(
        severity: sevWarning,
        time: 5.0,
        unitId: some(7),
        typeId: some(56),
        message: some("careful"),
      ),
    ]

  test "keeps what a crashed runner wrote to stderr":
    let daemon = startDaemon()
    defer: daemon.close()

    let simulation = daemon.wait(daemon.add(createDeck("crash")), timeoutMs = WaitMs)

    check simulation.succeeded == some(false)
    check simulation.diagnostics == @["Error: boom"]
    check simulation.trnrunMessage.get().endsWith(": Error: boom")

  test "returns logs only when requested":
    let daemon = startDaemon()
    defer: daemon.close()

    let
      simId = daemon.add(createDeck())
      simulation = daemon.wait(simId, timeoutMs = WaitMs)

    check daemon.simulation(simId).logs.len == 0
    check daemon.simulation(simId, withLogs = true) == simulation
    check daemon.simulations()[0].logs.len == 0
    check daemon.simulations(withLogs = true) == @[simulation]

  test "lists simulations by state":
    let daemon = startDaemon()
    defer: daemon.close()

    let
      runningId = daemon.add(createDeck("gate"))
      queuedId = daemon.add(createDeck())
    discard daemon.wait(runningId, until = ssRunning, timeoutMs = WaitMs)

    check daemon.simulations().len == 2
    check daemon.simulations({ssRunning})[0].simId == runningId
    check daemon.simulations({ssQueued})[0].simId == queuedId
    check daemon.simulations({ssFinished}).len == 0

  test "makes the deck absolute and sends settings":
    let daemon = startDaemon()
    defer: daemon.close()
    let
      deckFile = createDeck()
      previousDirectory = getCurrentDir()
    setCurrentDir(deckFile.parentDir())
    defer: setCurrentDir(previousDirectory)

    let
      settings = SimulationSettings(watchTmp: some(true), severity: some(sevFatal))
      simulation = daemon.simulation(daemon.add(deckFile.extractFilename(), settings))

    check simulation.deckFile == deckFile
    check simulation.label.isNone
    check simulation.trnrunOptions == %*{"watchTmp": true, "severity": "Fatal"}

  test "waits for a state given as an enum or text":
    let daemon = startDaemon()
    defer: daemon.close()

    let simId = daemon.add(createDeck("gate"))

    check daemon.wait(simId, until = ssRunning, timeoutMs = WaitMs).state == ssRunning
    check daemon.wait(simId, until = "RUNNING", timeoutMs = WaitMs).state == ssRunning
    check not compiles(daemon.wait(simId, until = "RUNING"))

  test "stops waiting after the timeout":
    let daemon = startDaemon()
    defer: daemon.close()

    let simId = daemon.add(createDeck("gate"))

    try:
      discard daemon.wait(simId, timeoutMs = 1)
      fail()
    except TrnrunError as error:
      check error.msg.contains("not FINISHED after 1 ms")

  test "cancels a running simulation":
    let daemon = startDaemon()
    defer: daemon.close()

    let simId = daemon.add(createDeck("gate"))
    discard daemon.wait(simId, until = ssRunning, timeoutMs = WaitMs)
    daemon.cancel(simId)
    let simulation = daemon.wait(simId, timeoutMs = WaitMs)

    check simulation.trnrunStatus == some(statusCancelled)
    check simulation.succeeded == some(false)

  test "releases a simulation only once it finished":
    let daemon = startDaemon()
    defer: daemon.close()

    let simId = daemon.add(createDeck("gate"))
    expect RequestError:
      daemon.release(simId)

    daemon.cancel(simId)
    discard daemon.wait(simId, timeoutMs = WaitMs)
    daemon.release(simId)

    check daemon.simulations().len == 0
    expect RequestError:
      discard daemon.simulation(simId)

  test "raises RequestError when trnrund refuses a request":
    let daemon = startDaemon()
    defer: daemon.close()

    try:
      daemon.cancel(999)
      fail()
    except RequestError as error:
      check error.msg.contains("999")
    expect RequestError:
      discard daemon.add(deckDirectory / "missing.dck")

  test "raises DaemonExitedError once closed, and closes again quietly":
    let daemon = startDaemon()
    daemon.close()
    daemon.close()

    expect DaemonExitedError:
      discard daemon.simulations()

  test "raises DaemonExitedError when trnrund cannot start":
    let missing = deckDirectory / "missing.exe"

    try:
      discard newDaemon(trnrundPath = Trnrund, trnrunPath = missing)
      fail()
    except DaemonExitedError as error:
      check error.msg.contains("code 2")
    expect DaemonExitedError:
      discard newDaemon(trnrundPath = missing, trnrunPath = getAppFilename())

removeDir(deckDirectory)
