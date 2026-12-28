#!/bin/bash

# Fuzzes the JSON deserializer with libFuzzer & AddressSanitizer.  See fuzz/README.md.
#
# Usage, from the smithy-swift project root directory:
#   scripts/fuzz.sh [seconds]    Fuzz for the given time, 60 seconds by default
#   scripts/fuzz.sh <file>...    Run the checks once on each file, e.g. to reproduce a failure
#
# Requires Linux, since Xcode's toolchains do not include libFuzzer.
# Set FUZZ_JOBS to the number of processes to fuzz with.  All CPUs are used by default.

# Stop on any failed step of this script
set -eo pipefail

if [ "$(uname)" != "Linux" ]; then
    echo "Fuzzing requires Linux.  See fuzz/README.md to run it in a container." >&2
    exit 1
fi

export SMITHY_SWIFT_FUZZ=1
build=(swift build --package-path fuzz -c release --sanitize fuzzer --sanitize address)
"${build[@]}" --product JSONDeserializerFuzzer
fuzzer="$("${build[@]}" --show-bin-path)/JSONDeserializerFuzzer"

# Swift's backtracer conflicts with AddressSanitizer, and can hang when the fuzzer crashes
export SWIFT_BACKTRACE=enable=no
# libFuzzer checks for leaks after each input.  The check at exit only finds a leak in libFuzzer itself.
export LSAN_OPTIONS="leak_check_at_exit=0:suppressions=$PWD/fuzz/lsan-suppressions.txt:print_suppressions=0"

if [ -f "$1" ]; then
    exec "$fuzzer" "$@"
fi

# Inputs that reach new code are kept in build/fuzz/corpus, so that a later run continues from them.
# Inputs that fail are saved to build/fuzz/failures.
mkdir -p build/fuzz/corpus build/fuzz/failures
"$fuzzer" \
    -fork="${FUZZ_JOBS:-$(nproc)}" \
    -max_total_time="${1:-60}" \
    -timeout=10 \
    -rss_limit_mb=2048 \
    -dict=fuzz/json.dict \
    -artifact_prefix=build/fuzz/failures/ \
    build/fuzz/corpus fuzz/corpus/json-deserializer
