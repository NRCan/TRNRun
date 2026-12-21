## Finds the trnrun and trnrund release matching this library's `Version`,
## downloaded once into the user's cache.

import std/[os, osproc, strutils, tempfiles]

const Version* = "0.11.0" ## trnrund release this library speaks to; scripts/Set-Version.ps1 keeps it current.

const ReleaseUrl = "https://github.com/NRCan/TRNRun/releases/download/" & Version & "/"

type TrnrunError* = object of CatchableError
  ## Base of the errors this package raises.

proc releaseExe*(name: string): string =
  ## Returns the path of this library's release of `name`, `trnrun` or `trnrund`, downloading it once.
  ##
  ## Raises `TrnrunError` if the download fails, and `OSError` or `IOError` if the cache cannot be written.
  let dir = getCacheDir("trnrun") / Version
  result = dir / name & ".exe"
  if fileExists(result):
    return
  createDir(dir)
  # Extracted beside the target, then renamed, so no process ever runs a half-written exe.
  let tmp = createTempDir("download-", "", dir)
  defer: removeDir(tmp)
  let zip = name & "-v" & Version & "-win_amd64.zip"
  # Windows' own curl and tar: Git's GNU tar, when first on PATH, cannot read zip files.
  let system32 = getEnv("SystemRoot", r"C:\Windows") / "System32"
  let steps = [
    (system32 / "curl.exe", @["--fail", "--location", "--silent", "--show-error", "--output", tmp / zip, ReleaseUrl & zip]),
    (system32 / "tar.exe", @["-xf", tmp / zip, "-C", tmp, name & ".exe"]),
  ]
  for (exe, args) in steps:
    let (output, code) = execCmdEx(quoteShellCommand(@[exe] & args))
    if code != 0:
      raise newException(TrnrunError,
        "Cannot download " & ReleaseUrl & zip & ": " & output.strip() &
        "\nDownload and extract it yourself, then pass the exe paths to newDaemon.")
  try:
    moveFile(tmp / name & ".exe", result)
  except OSError:
    if not fileExists(result): # Otherwise another process finished the same download first.
      raise
