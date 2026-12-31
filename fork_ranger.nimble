# Package

version       = "0.1.0"
author        = "Antonio Murgia"
description   = "Fork monitor: what your forks miss, and what you have not contributed back"
license       = "MIT"

srcDir        = "src"
bin           = @["fork_ranger"]

# Dependencies

requires "nim >= 2.2.4"
requires "yammy >= 0.1.1"
requires "nimaki >= 0.4.0"

taskRequires "buildguide", "nimib >= 0.4.3"

task test, "run the tests":
  exec "nim c -r --hints:off --outdir:bin tests/tall.nim"

task buildguide, "build the executable guide into site/guide":
  exec "nim r --hints:off docsrc/guide.nim"
