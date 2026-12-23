#!/usr/bin/env bash
# Runs a command for at most the given minutes: one stuck test must not use up the Mac
# minutes of the whole run (macOS has no `timeout`). When time is up the command gets an
# interrupt, so xcodebuild can still write its results, and is killed 30 s later.
# Usage: scripts/ci/limit.sh 20 xcodebuild test-without-building ...
# Exit code: the command's own, or 142 when time was up.
set -uo pipefail

exec perl -MPOSIX=:sys_wait_h -e '
  my $minutes = shift @ARGV;
  my $child = fork() // die "fork: $!\n";
  if (!$child) { exec @ARGV or die "cannot run $ARGV[0]: $!\n"; }
  my $end = time() + 60 * $minutes;
  while (time() < $end) {
    if (waitpid($child, WNOHANG) == $child) {
      exit(($? & 127) ? 128 + ($? & 127) : $? >> 8);
    }
    select(undef, undef, undef, 0.5);
  }
  print STDERR "error: stopped after $minutes minutes: @ARGV[0, 1]\n";
  kill "INT", $child;
  for (1 .. 60) {
    exit 142 if waitpid($child, WNOHANG) == $child;
    select(undef, undef, undef, 0.5);
  }
  kill "KILL", $child;
  waitpid($child, 0);
  exit 142;
' "$@"
