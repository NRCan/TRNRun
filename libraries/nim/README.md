<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/NRCan/TRNRun/main/assets/trnrun-white.svg">
    <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/NRCan/TRNRun/main/assets/trnrun-black.svg">
    <img alt="TRNRun" src="https://raw.githubusercontent.com/NRCan/TRNRun/main/assets/trnrun-black.svg">
  </picture>
</p>

Thin Nim client for running and monitoring
[TRNSYS](https://www.trnsys.com/) batch simulations. The package downloads the
[`trnrun.exe`](https://github.com/NRCan/TRNRun/tree/main/components/trnrun) runner and the
[`trnrund.exe`](https://github.com/NRCan/TRNRun/tree/main/components/trnrund)
daemon on first use. `Daemon` has one proc per trnrund command and returns
simulations as typed `Simulation` objects.

## Contents

- [Requirements](#requirements)
- [Installation](#installation)
- [Quick start](#quick-start)
- [Run a batch](#run-a-batch)
- [`SimulationSettings`](#simulationsettings)
- [`Daemon`](#daemon)
- [`Simulation`](#simulation)
- [Follow progress](#follow-progress)
- [Examples](#examples)

## Requirements

- Windows x64
- Nim 2.2.12 or newer
- TRNSYS 17 or 18
- Optional: [Type3830 Progress Tracker](https://github.com/NRCan/TRNRun/tree/main/components/type3830) for
  progress and stall monitoring

## Installation

Install with Nimble:

```powershell
nimble install "https://github.com/NRCan/TRNRun?subdir=libraries/nim"
```

Or from a clone of the repository:

```powershell
Set-Location libraries/nim
nimble install
```

## Quick start

```nim
import trnrun

let daemon = newDaemon(workers = 1)

let simId = daemon.add(r"C:\path\to\deck.dck", SimulationSettings(keepAwake: some(true)))
let simulation = daemon.wait(simId)

if simulation.succeeded.get():
  echo "Completed: ", simulation.deckFile
else:
  echo "Failed: ", simulation.deckFile
```

## Run a batch

```nim
import std/os
import trnrun

let settings = SimulationSettings(keepAwake: some(true))
let daemon = newDaemon(workers = 4)

var simIds: seq[int]
for deck in walkFiles(r"C:\path\to\decks\*.dck"):
  simIds.add(daemon.add(deck, settings))

var succeeded = 0
for simId in simIds:
  if daemon.wait(simId).succeeded.get():
    inc succeeded
echo succeeded, " succeeded, ", simIds.len - succeeded, " failed"
```

## `SimulationSettings`

`SimulationSettings` defines how one deck is launched and monitored. Each field
that is set becomes the
[TRNRun Runner option](https://github.com/NRCan/TRNRun/tree/main/components/trnrun#settings)
of the same name, such as `watchTmp` for `--watchTmp`; a field left at `none`
keeps the runner's default, listed below. TRNRun checks the values when the
simulation starts, so a bad value finishes it with status `ERROR`.

Every field is an `Option`, so wrap values in `some`. `trnrun` re-exports
`std/options`:

```nim
import trnrun

let settings = SimulationSettings(keepAwake: some(true), pollMs: some(10))
discard daemon.add(deck, settings)  # keepAwake = true, pollMs = 10
discard daemon.add(deck)            # every runner default
```

### Executable and window

- _`trnexePath`_ (`string`, default: `C:\TRNSYS18\Exe\TrnEXE64.exe`)

  Path to the `TrnEXE64.exe` or `TrnEXE.exe` executable. A relative path
  resolves from the working directory; a missing file raises `IOError` from
  `add` before the simulation is queued.

- _`guiVisibility`_ (`GuiVisibility`, default: `guiHidden`)

  Controls the TRNSYS simulation window:

  - `guiKeepOpen`: show the window and leave it open after the simulation.
  - `guiAutoClose`: show the window and close it after the simulation.
  - `guiMinimized`: minimize the window and leave it open afterward.
  - `guiMinimizedAuto`: minimize the window and close it afterward.
  - `guiHidden`: hide the window and close it after the simulation.

### Launch detection

- _`waitForGui`_ (`bool`, default: `true`)

  Wait for a recognized TRNSYS simulation window as part of the launch-readiness checks.

- _`waitForLst`_ (`bool`, default: `true`)

  Wait for the component-order header in the deck's `.lst` file.

- _`waitForTmp`_ (`bool`, default: `false`)

  Wait for a Type3830 `.tmp` file. Do not enable this for a deck without
  Type3830, or launch detection will wait until its deadline.

- _`detectTimeout`_ (`int`, default: `300_000`)

  Maximum time, in milliseconds, to wait for launch readiness. Set to `0` to
  wait indefinitely. The runner holds the launch mutex for the current Windows
  session until detection completes.

- _`extraDelay`_ (`int`, default: `0`)

  Additional delay in milliseconds after all enabled readiness checks pass.

### Runtime monitoring

- _`pollMs`_ (`int`, default: `100`)

  Polling interval in milliseconds for the TRNSYS process and output files.

- _`watchLog`_ (`bool`, default: `true`)

  Read the deck's `.log` file and report its entries as `logs`.

- _`watchTmp`_ (`bool`, default: `true`)

  Read Type3830 `.tmp` updates and report the simulation period and progress.
  Required for progress-based `statusCancelled` and `statusStalled` outcomes.
  Without Type3830 in the deck, an early exit is reported as `statusDone`.

- _`watchTimeout`_ (`int`, default: `0`)

  Maximum runtime-monitoring duration in milliseconds. `0` means unlimited.

- _`stallTimeout`_ (`int`, default: `0`)

  Maximum milliseconds without simulation-time progress. `0` disables stall
  detection. Requires `watchTmp` and a valid Type3830 snapshot.

- _`killOnTimeout`_ (`bool`, default: `false`)

  Terminate the TRNSYS process when launch detection or runtime monitoring
  times out. If disabled, a detection timeout proceeds to runtime monitoring;
  after a runtime-monitoring timeout, the runner stops polling and waits for
  the process to exit.

- _`killOnStall`_ (`bool`, default: `false`)

  Terminate the TRNSYS process after detecting a stall. Without it, the runner
  waits for the process to exit.

### Output and cleanup

- _`clean`_ (`bool`, default: `false`)

  Delete `.tmp`, `.log`, `.lst`, and `.PTI` sidecar files after a successful
  run.

- _`severity`_ (`LogSeverity`, default: `sevNotice`)

  Minimum reported log severity: `sevNotice`, `sevWarning`, or `sevFatal`.

- _`writeEvents`_ (`bool`, default: `false`)

  Mirror the runner events to a `.jsonl` file beside the deck, replacing any
  existing file when the run starts.

- _`keepAwake`_ (`bool`, default: `false`)

  Block idle PC sleep until the run ends.

A configuration with every field set explicitly:

```nim
import trnrun

let settings = SimulationSettings(
  trnexePath: some(r"C:\TRNSYS18\Exe\TrnEXE64.exe"),
  guiVisibility: some(guiHidden),
  waitForGui: some(true),
  waitForLst: some(true),
  waitForTmp: some(true),
  detectTimeout: some(300_000),
  extraDelay: some(0),
  pollMs: some(100),
  watchLog: some(true),
  watchTmp: some(true),
  watchTimeout: some(300_000),
  stallTimeout: some(300_000),
  clean: some(true),
  killOnTimeout: some(true),
  killOnStall: some(true),
  severity: some(sevNotice),
  writeEvents: some(false),
  keepAwake: some(true),
)
```

## `Daemon`

`Daemon` owns one `trnrund.exe` and has one proc per
[trnrund command](https://github.com/NRCan/TRNRun/tree/main/components/trnrund#request-protocol).
Nothing runs in the background: each `Simulation` it returns is a snapshot, so
ask again for the current one. It is not thread-safe: share one across threads
only behind a lock.

### Parameters

`newDaemon` starts trnrund and returns once it answers. trnrund stops when your
program exits, killing unfinished runs:

- _`workers`_ (`int`, default: logical processor count minus one, at least `1`)

  Maximum number of simulations running at once. Additional simulations wait
  in the queue.

- _`trnrundPath`_ (`string`, default: downloaded `trnrund.exe`)

  Path to the `trnrund.exe` executable.

- _`trnrunPath`_ (`string`, default: downloaded `trnrun.exe`)

  Path to the `trnrun.exe` executable.

An explicitly configured daemon, which downloads nothing:

```nim
import trnrun

let daemon = newDaemon(
  workers = 4,
  trnrundPath = r"C:\path\to\trnrund.exe",
  trnrunPath = r"C:\path\to\trnrun.exe",
)
```

### Procs

- _`add(deckFile: string, settings = SimulationSettings(), label = none(string)): int`_

  Queue `deckFile` and return its `simId`. A relative path resolves from the
  working directory; `label` is free text stored with the simulation.

- _`simulation(simId: int, withLogs = false): Simulation`_

  Return one simulation, without `logs` unless `withLogs` is `true`.

- _`simulations(states = {ssQueued .. ssFinished}, withLogs = false): seq[Simulation]`_

  Return every unreleased simulation in one of `states`, oldest first.

- _`wait(simId: int, until = ssFinished, timeoutMs = 0): Simulation`_

  Block until the simulation reaches `until` and return it with its `logs` so
  far. `until` may also be literal text, such as `"RUNNING"`. A simulation that
  ends without starting, such as a cancelled one, counts as past `ssRunning`.
  Raises `TrnrunError` after `timeoutMs` milliseconds, `0` for no limit; the
  simulation itself keeps going.

- _`cancel(simId: int)`_

  Stop a queued or running simulation; one already finished is left unchanged.
  It then finishes with status `statusCancelled`.

- _`release(simId: int)`_

  Forget a finished simulation and its logs.

- _`request(request: JsonNode): JsonNode`_

  Send any raw trnrund request and return its raw response.

- _`close()`_

  Stop `trnrund.exe` before your program exits, killing unfinished runs. If it
  does not exit within 10 seconds, it is killed.

`RequestError` is raised when trnrund refuses a request, such as for a missing
deck, an unknown `simId`, or releasing an unfinished run, and
`DaemonExitedError`, with trnrund's exit code and stderr, when it no longer
answers. Both derive from `TrnrunError`, which is also raised when a download
fails or a response is invalid. Simulation outcomes do not raise: inspect each
simulation's `succeeded`, `trnrunStatus`, and `exitCode` instead.

Example daemon workflow:

```nim
import std/json
import trnrun

let settings = SimulationSettings(keepAwake: some(true))
let daemon = newDaemon(workers = 2)

let first = daemon.add(r"C:\path\to\first.dck", settings)
let second = daemon.add(r"C:\path\to\second.dck", settings, label = some("second"))

echo "First state: ", daemon.simulation(first).state
echo "Running: ", daemon.simulations({ssRunning}).len

daemon.cancel(second)
let cancelled = daemon.wait(second)
echo "Second status: ", cancelled.trnrunStatus.get(), ", ", cancelled.logs.len, " log entries"
daemon.release(second)

try:
  daemon.release(first)
except RequestError as error:
  echo "First not finished: ", error.msg

let raw = daemon.request(%*{"cmd": "simulations", "state": "RUNNING"})
echo "Raw response: ", raw
```

## `Simulation`

`Simulation` is a snapshot of one run, holding trnrund's
[simulation fields](https://github.com/NRCan/TRNRun/tree/main/components/trnrund#simulation-fields)
under the same names. An `Option` field is `none` until the runner reports it.

### Fields

- _`simId`_ (`int`)

  Identifier assigned by the daemon, never reused.

- _`deckFile`_ (`string`)

  Absolute path to the submitted deck.

- _`label`_ (`Option[string]`)

  Label it was added with.

- _`trnrunOptions`_ (`JsonNode`)

  Runner options it was added with, such as `{"keepAwake":true}`.

- _`state`_ (`SimulationState`)

  `ssQueued` while waiting for a worker, `ssRunning` once the runner started,
  and `ssFinished` once it completed, failed, or was cancelled. Wait on
  `state`, not `trnrunStatus`: `trnrunStatus` can already be `statusDone` while
  `state` is `ssRunning`.

- _`isFinished`_ (`bool`)

  Whether `state` is `ssFinished`; the log entries are then complete.

- _`trnrunStatus`_, _`trnrunMessage`_ (`Option[SimulationStatus]`, `Option[string]`)

  Latest runner status and its detail.

- _`succeeded`_ (`Option[bool]`)

  Set once finished. `true` only with status `statusDone`, exit code `0`, and
  no `error`.

- _`exitCode`_ (`Option[int]`)

  Runner exit code; `none` if it was cancelled or never started.

- _`error`_ (`Option[string]`)

  Why the daemon failed or cancelled the run.

- _`simTime`_, _`percent`_, _`elapsedMs`_, _`etaMs`_ (`Option[float]`)

  Latest Type3830 progress. `simTime` is in simulated hours, `percent` is a
  fraction from `0` to `1`, and `elapsedMs` and `etaMs` are milliseconds.

- _`startTime`_, _`stopTime`_, _`timeStep`_ (`Option[float]`)

  Simulation period reported by Type3830, in simulated hours.

- _`setting`_ (`Option[JsonNode]`)

  Settings the runner applied, its defaults included, keyed by the runner's
  option names.

- _`notices`_, _`warnings`_, _`fatals`_ (`int`)

  Number of log entries so far, by severity, counted even when `logs` is empty.

- _`logs`_ (`seq[LogEvent]`)

  Log entries, oldest first; filled in by `wait`, or when asked for with
  `withLogs`.

- _`submittedAt`_, _`startedAt`_, _`finishedAt`_ (`Option[string]`)

  UTC ISO 8601 times, such as `2026-10-22T14:03:12.345Z`; `startedAt` stays
  `none` for a simulation that never started.

An example inspecting every field:

```nim
import std/json
import trnrun

let daemon = newDaemon(workers = 1)
let simId = daemon.add(r"C:\path\to\deck.dck", SimulationSettings(keepAwake: some(true)))
let simulation = daemon.wait(simId)

echo "ID: ", simulation.simId
echo "Deck: ", simulation.deckFile
echo "Label: ", simulation.label
echo "Runner options: ", simulation.trnrunOptions
echo "State: ", simulation.state
echo "Finished: ", simulation.isFinished
echo "Status: ", simulation.trnrunStatus, " ", simulation.trnrunMessage
echo "Succeeded: ", simulation.succeeded
echo "Exit code: ", simulation.exitCode
echo "Error: ", simulation.error
echo "Progress: ", simulation.percent, " at ", simulation.simTime, " h"
echo "Elapsed: ", simulation.elapsedMs, " ms, ETA: ", simulation.etaMs, " ms"
echo "Period: ", simulation.startTime, " to ", simulation.stopTime, " by ", simulation.timeStep, " h"
echo "Runner settings: ", simulation.setting
echo "Notices: ", simulation.notices
echo "Warnings: ", simulation.warnings
echo "Fatals: ", simulation.fatals
echo "Logs: ", simulation.logs
echo "Times: ", simulation.submittedAt, ", ", simulation.startedAt, ", ", simulation.finishedAt
```

## Follow progress

To draw your own display, poll the started simulations and release each one
once finished:

```nim
import std/[os, strformat]
import trnrun

let decks = [r"C:\path\to\first.dck", r"C:\path\to\second.dck"]
let settings = SimulationSettings(keepAwake: some(true))
let daemon = newDaemon(workers = 2)

for deck in decks:
  discard daemon.add(deck, settings)

var remaining = decks.len
while remaining > 0:
  for sim in daemon.simulations({ssRunning, ssFinished}):
    let name = sim.deckFile.extractFilename
    if sim.isFinished:
      echo &"[{sim.simId}] {name}: {sim.trnrunStatus.get()}"
      daemon.release(sim.simId)
      dec remaining
    else:
      echo &"[{sim.simId}] {name}: {int(sim.percent.get(0.0) * 100)}%"
  sleep(1000)
```

## Examples

Runnable examples are in
[`examples`](https://github.com/NRCan/TRNRun/tree/main/libraries/nim/examples).
From a clone of this repository, in `libraries/nim`:

```powershell
# One simulation with Type3830 progress.
nim r examples/example_daemon.nim

# 10 simulations, four at a time.
nim r examples/example_batch.nim
```
