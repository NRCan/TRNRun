## Downloads this library's release into an empty cache and starts a daemon from it.
##
## Manual, not run by `nimble test`: it needs network, and the release for `Version`
## exists only once published.
##
## Usage:
##
##   nim r tests/manual_download.nim

import std/[os, osproc, strutils, tempfiles]

import ../src/trnrun


proc main() =
  let cache = createTempDir("trnrun-cache-", "")
  defer: removeDir(cache)
  putEnv("LOCALAPPDATA", cache) # getCacheDir's root on Windows.
  for name in ["trnrun", "trnrund"]:
    let exe = releaseExe(name)
    doAssert exe.startsWith(cache), exe
    doAssert execProcess(exe, args = ["--version"], options = {}).strip() == Version
    doAssert releaseExe(name) == exe # Second call finds it without downloading.
  let daemon = newDaemon()
  defer: daemon.close()
  doAssert daemon.simulations().len == 0
  echo "OK: release ", Version, " downloaded and answering"

main()
