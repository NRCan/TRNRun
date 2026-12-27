## Shows simulations in the terminal: one live line per running one, and one printed line per finished one.
##
## When stdout is not a terminal, such as a file or a pipe, only the finished lines are printed.

import std/[exitprocs, math, options, sequtils, strformat, strutils, terminal, times, unicode]
import ./simulation

const
  BarWidth = 20
  NameWidth = 32
  HideCursor = "\e[?25l"
  ShowCursor = "\e[?25h"

type Display* = ref object
  ## Live lines of running simulations; finished ones are printed above them, once.
  ##
  ## On Windows, Ctrl+C stops a live display for good, even if the program handles it and goes on.
  live: bool ## Whether stdout is a terminal, which can redraw and colour lines.
  shown: seq[string] ## Live lines on screen, just above the cursor.

when defined(windows):
  import std/[widestrs, winlean]

  var interrupted {.volatile.}: bool ## Set by Ctrl+C

  proc writeConsole(console: Handle, text: WideCString, len: DWORD, written: ptr DWORD, reserved: pointer): WINBOOL {.
    stdcall, dynlib: "kernel32", importc: "WriteConsoleW", sideEffect.}

  proc setConsoleCtrlHandler(handler: pointer, add: WINBOOL): WINBOOL {.
    stdcall, dynlib: "kernel32", importc: "SetConsoleCtrlHandler", sideEffect.}

  # Windows calls this on a thread of its own, where Nim's stack traces and checks would crash.
  {.push stackTrace: off, checks: off.}
  proc showCursorOnCtrlC(event: DWORD): WINBOOL {.stdcall.} =
    ## Stops drawing and shows the cursor, then leaves the event to the program's own handling by returning 0.
    interrupted = true
    var written: DWORD = 0
    discard writeFile(getStdHandle(STD_OUTPUT_HANDLE), cstring(ShowCursor), DWORD(ShowCursor.len), addr written, nil)
    return 0
  {.pop.}

proc newDisplay*(): Display =
  ## Prepares a display on stdout; nothing shows until the first `update`.
  result = Display(live: stdout.isatty())
  if result.live:
    when defined(windows):
      let console = getStdHandle(STD_OUTPUT_HANDLE)
      var mode: DWORD = 0
      if getConsoleMode(console, addr mode) != 0:
        discard setConsoleMode(console, mode or ENABLE_VIRTUAL_TERMINAL_PROCESSING)
    # The program can end while live lines hide the cursor; Ctrl+C may skip exit procs.
    addExitProc(proc() = stdout.write(ShowCursor))
    when defined(windows):
      discard setConsoleCtrlHandler(showCursorOnCtrlC, 1)

# Rendering
func duration(ms: Option[float]): string =
  ## Formats milliseconds as `HH:MM:SS`, or `--:--:--` if none.
  if ms.isNone:
    return "--:--:--"
  let seconds = max(int(ms.get() / 1000), 0)
  return &"{seconds div 3600:02}:{seconds div 60 mod 60:02}:{seconds mod 60:02}"

proc elapsedMs(sim: Simulation): Option[float] =
  ## Returns TRNRun's elapsed time, else the wall-clock time since the start, as without Type3830.
  if sim.elapsedMs.isSome or sim.startedAt.isNone:
    return sim.elapsedMs
  proc toTime(timestamp: string): Time =
    parse(timestamp, "yyyy-MM-dd'T'HH:mm:ss'.'fff'Z'", utc()).toTime()
  let finish = if sim.finishedAt.isSome: sim.finishedAt.get().toTime() else: getTime()
  return some(float((finish - sim.startedAt.get().toTime()).inMilliseconds))

func hours(value: float): string =
  ## Formats simulated hours, such as ` 8,760`.
  return align(insertSep($int(round(value)), ','), 6)

func statusColor(sim: Simulation): string =
  ## Returns the ANSI code of a final status, empty for the others; `DONE` is red if the simulation still failed.
  case sim.trnrunStatus.get(statusPending)
  of statusDone: ansiForegroundColorCode(if sim.succeeded == some(false): fgRed else: fgGreen)
  of statusCancelled: ansiForegroundColorCode(fgYellow)
  of statusError, statusTimeout, statusStalled: ansiForegroundColorCode(fgRed)
  of statusPending, statusLaunching, statusRunning: ""

proc render*(sim: Simulation, color = false): string =
  ## Returns one line with the simulation's ID, name, status, log counts, times and progress bar.
  ##
  ## Values not reported yet show as placeholders; `color` colours a final status with ANSI codes.
  var name = sim.label.get(sim.deckFile)
  if name.runeLen > NameWidth:
    name = "…" & name.runeSubStr(1 - NameWidth) # The end of a path tells decks apart.
  var status = alignLeft(if sim.trnrunStatus.isSome: $sim.trnrunStatus.get() else: $sim.state, 10)
  if color:
    let code = statusColor(sim)
    if code.len > 0:
      status = code & status & ansiResetCode
  let
    logs = &"N:{sim.notices} W:{sim.warnings} F:{sim.fatals}"
    filled = clamp(int(float(BarWidth) * sim.percent.get(0.0)), 0, BarWidth)
    bar = repeat('#', filled) & repeat('-', BarWidth - filled)
    simTime =
      if sim.simTime.isSome and sim.stopTime.isSome: hours(sim.simTime.get()) & " / " & hours(sim.stopTime.get())
      else: "- / -"
    percent = if sim.percent.isSome: &"({int(round(sim.percent.get() * 100))}%)" else: ""
  return &"[{sim.simId}] {name:<32} | Status: {status} | Logs: {logs:<12}" &
    &" | Elapsed: {duration(sim.elapsedMs())} | ETA: {duration(sim.etaMs)} | [{bar}] {simTime} {percent}"

func frame*(shown: var seq[string], running, printed: openArray[string], width, height: int): string =
  ## Returns the text that replaces the live lines `shown` with `printed`, then `running`; updates `shown`.
  ##
  ## Drawn in a terminal of `width` by `height`; empty if nothing changed. The
  ## cursor is hidden while there are live lines. Those that do not fit are only
  ## counted: once scrolled off the top, they could not be replaced.
  func rows(line: string): int = max(line.runeLen - 1, 0) div width + 1 # The terminal wraps long lines.

  var
    lines: seq[string] = @[]
    free = height - 2 # One row for the count of hidden lines, one for the cursor.
  for line in running:
    free -= rows(line)
    if free < 0:
      break
    lines.add(line)
  if lines.len < running.len:
    lines.add("… and " & $(running.len - lines.len) & " more running")
  if printed.len == 0 and lines == shown:
    return ""

  var previousRows = 0
  for line in shown:
    previousRows += rows(line)
  result = if previousRows == 0: HideCursor else: ""
  if previousRows > 0:
    result.add("\e[" & $previousRows & "F") # Up to the first live line.
  if printed.len > 0:
    result.add("\e[J")
    for line in printed:
      result.add(line & "\n")
  # Overwritten in place: erasing the live lines first would make them flicker.
  for line in lines:
    result.add(line)
    if line.runeLen mod width != 0: # After a full row the cursor is still on its last character, which this would erase.
      result.add("\e[K")
    result.add("\n")
  result.add("\e[J") # Erases leftover rows below.
  if lines.len == 0:
    result.add(ShowCursor)
  shown = lines

# Public API
proc draw(self: Display, running, printed: openArray[string]) =
  ## Writes one frame to the terminal at once.
  when defined(windows):
    if interrupted: # The program can take seconds to end; a frame would overwrite what is printed meanwhile.
      return
  let text = frame(self.shown, running, printed, terminalWidth(), terminalHeight())
  stdout.flushFile()

  when defined(windows):
    let wide = newWideCString(text)
    var written: DWORD = 0
    discard writeConsole(getStdHandle(STD_OUTPUT_HANDLE), wide, DWORD(wide.len), addr written, nil)
  else:
    stdout.write(text)
    stdout.flushFile()

proc update*(self: Display, running, finished: openArray[Simulation]) =
  ## Prints the newly `finished` simulations, then redraws the `running` ones as live lines.
  ##
  ## Pass each finished simulation only once.
  let printed = finished.mapIt(render(it, color = self.live))
  if self.live:
    self.draw(running.mapIt(render(it)), printed)
  elif printed.len > 0:
    stdout.write(printed.join("\n") & "\n")
    stdout.flushFile()

proc clear*(self: Display) =
  ## Erases the live lines, until the next `update`; printed lines stay.
  ##
  ## Call it before printing to the terminal yourself after an `update`.
  if self.shown.len > 0:
    self.draw([], [])
