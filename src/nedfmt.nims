# Compile settings for src/nedfmt.nim (the formatter on its own), as for ned (ned.nims)

when defined(release) or defined(danger):
  switch("opt", "speed")
  switch("stackTrace", "off")
  switch("lineTrace", "off")
  # -d:lto: link-time optimisation — 5-10% less time in the engine and the formatter, a 7% smaller binary, 1.5 MB
  # less memory at start (measured), for a build that takes about twice as long. The release binaries are built
  # with it; gcc, or clang with a linker that does LTO (lld, Apple's)
  if defined(lto):
    # (gcc: without merging identical functions, -fno-ipa-icf. With Nim 2.4.4 gcc 14 and newer merged functions
    #  whose callers it had optimised on the other's behalf: a table read back after a call came out empty, and
    #  nedls crashed at the first edit. About 0.5 MB (2%) larger; clang is not affected)
    put("gcc.options.speed", get("gcc.options.speed") & " -flto -fno-ipa-icf")
    put("gcc.options.linker", get("gcc.options.linker") & " -flto=auto -fno-ipa-icf -w")
    put("clang.options.speed", get("clang.options.speed") & " -flto")
    put("clang.options.linker", get("clang.options.linker") & " -flto -w")

switch("mm", "orc")
