## Turns the importing test program into a fake TRNRun, plus deck helpers for tests.
##
## trnrund starts the runner as `<trnrun> <deck> <args...>`, so started with a
## `.dck`, the program plays TRNRun and exits before any test runs; tests pass
## `getAppFilename()` as the TRNRun path. The deck name up to its first `-`
## picks the behaviour: `done` reports a finished run; `gate` does the same
## once the deck's `.go` file exists; `fail` reports a fatal log and exits 1;
## `crash` only writes to stderr and exits 1.

{.used.}

import std/[os, strutils, tempfiles]

const
  Trnrund* = currentSourcePath.parentDir / "../../../components/trnrund/build/trnrund.exe"
  DoneEvents = [
    """{"kind":"STATUS","status":"RUNNING","message":""}""",
    """{"kind":"CONFIG","start":0,"stop":10,"step":1}""",
    """{"kind":"LOG","severity":"Warning","time":5,"unitId":7,"typeId":56,"message":"careful"}""",
    """{"kind":"PROGRESS","time":10,"percent":1,"elapsedMs":5,"etaMs":0}""",
    """{"kind":"STATUS","status":"DONE","message":""}""",
  ]
  FailEvents = [
    """{"kind":"LOG","severity":"Fatal","time":5,"unitId":7,"typeId":56,"message":"bad","information":"why"}""",
    """{"kind":"STATUS","status":"ERROR","message":""}""",
  ]

let params = commandLineParams()
if params.len > 0 and params[0].endsWith(".dck"):
  if params[0].splitFile().name.startsWith("gate-"):
    for _ in 1..3000: # 30 s at most.
      if fileExists(params[0].changeFileExt("go")):
        break
      sleep(10)
  if params[0].splitFile().name.startsWith("crash-"):
    stderr.writeLine("Error: boom")
    quit(1)
  if params[0].splitFile().name.startsWith("fail-"):
    for event in FailEvents:
      stdout.writeLine(event)
    quit(1)
  for event in DoneEvents:
    stdout.writeLine(event)
  quit(0)

let deckDirectory* = createTempDir("trnrun-nim-", "")

proc createDeck*(mode = "done"): string =
  ## Creates an empty deck whose name picks the fake TRNRun behaviour `mode`; returns its path.
  let (file, path) = createTempFile(mode & "-", ".dck", deckDirectory)
  file.close()
  return path
