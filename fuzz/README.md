# Fuzz tests

Fuzzes the JSON deserializer in `SmithyJSON` with [libFuzzer](https://llvm.org/docs/LibFuzzer.html), which generates
inputs & keeps the ones that reach new code. AddressSanitizer detects memory errors, which matter here because the
deserializer reads JSON through an unsafe pointer without checking bounds.

For each input, `JSONDeserializerChecks` verifies that:

- Reading never crashes, leaks, or takes longer than 10 seconds, whether or not the input is valid JSON.
- Values that are skipped are validated the same as values that are read.
- A structure with a member of every type is only read from valid JSON, has the same values as a document read from the
  same JSON, and gives the same outcome when read again.
- A document is unchanged after it is serialized & read again.
- Foundation's `JSONSerialization` accepts the same JSON & reads the same values, aside from known differences, which
  are listed in the code (Linux only).

## Running

libFuzzer is not included in Xcode's toolchains, so fuzzing requires Linux. From the smithy-swift root directory:

```
./scripts/fuzz.sh 300    # fuzz for 300 seconds
```

On a Mac, run it in a container:

```
docker run --rm -v "$PWD":/smithy-swift -w /smithy-swift swift:6.4-noble \
  bash -c 'apt-get update && apt-get install -y libssl-dev && ./scripts/fuzz.sh 300'
```

Delete `fuzz/.build` when switching between Mac & Linux.

## When an input fails

The input is saved to `build/fuzz/failures`; in CI, it's in the `fuzz-failures` artifact.

1. Reproduce it with `./scripts/fuzz.sh <file>`.
2. Copy it to `corpus/json-deserializer`, with a name that describes it.
3. Fix the bug. `swift test --package-path fuzz` runs the checks on the corpus, and works on Mac, so it can be debugged
   in Xcode. AddressSanitizer may be needed to see a memory error: add `--sanitize address`.
