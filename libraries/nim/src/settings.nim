## Defines the TRNRun options of a simulation and converts them for trnrund.
##
## Fields are named after TRNRun's flags; see `trnrun.exe --help` for each one.
## TRNRun checks the values when the simulation starts, and a bad one finishes
## the simulation with an error.

import std/[json, options, os]
import ./simulation

type
  GuiVisibility* = enum
    ## TrnEXE window mode.
    guiKeepOpen = "keep" # Visible; window stays open after the run.
    guiAutoClose = "auto" # Visible; window closes when the run finishes.
    guiMinimized = "min" # Minimized; window stays open after the run.
    guiMinimizedAuto = "minAuto" # Minimized; closes after the run.
    guiHidden = "hidden" # No window at all.

  SimulationSettings* = object
    ## Options for one simulation; a field left none keeps TRNRun's default.
    trnexePath*: Option[string]
    guiVisibility*: Option[GuiVisibility]
    waitForGui*: Option[bool]
    waitForLst*: Option[bool]
    waitForTmp*: Option[bool]
    detectTimeout*: Option[int] ## In ms, like every duration here.
    extraDelay*: Option[int]
    watchLog*: Option[bool]
    watchTmp*: Option[bool] ## Needs Type3830 in the deck.
    watchTimeout*: Option[int]
    stallTimeout*: Option[int]
    pollMs*: Option[int]
    clean*: Option[bool]
    killOnTimeout*: Option[bool]
    killOnStall*: Option[bool]
    severity*: Option[LogSeverity]
    writeEvents*: Option[bool]
    keepAwake*: Option[bool]

proc toTrnrunOptions*(settings: SimulationSettings): JsonNode =
  ## Returns trnrund's `trnrunOptions` from the fields that are set, such as `{"watchTmp": true}`.
  ##
  ## Makes `trnexePath` absolute from the working directory; raises `IOError`
  ## if it is set but is not a file.
  result = newJObject()
  for name, value in settings.fieldPairs:
    if value.isSome:
      result[name] = %value.get()

  if settings.trnexePath.isSome:
    let path = absolutePath(settings.trnexePath.get())
    if not fileExists(path):
      raise newException(IOError, "TrnEXE executable not found: " & path)
    result["trnexePath"] = %path
