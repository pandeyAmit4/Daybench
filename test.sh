#!/bin/zsh
# Compiles Daybench's sources with Tests/Tests.swift in place of the app itself, and runs the checks.
set -euo pipefail
cd "$(dirname "$0")"
SWIFT_FLAGS=-suppress-warnings Tools/compile.sh build/tests build/testwork $(find Sources Tests -name '*.swift' ! -name DaybenchApp.swift | sort)
# If a check never finishes, that's a failure too.
perl -e 'alarm 60; exec @ARGV' build/tests
