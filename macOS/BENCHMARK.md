# macOS benchmark protocol

The AppKit target uses an independent driver, [BenchDriver.c](Sources/BenchDriver.c).
It links the repository's [portable kernel](../legacy-v1/cpuz_bench_neon.c).
The arm64 slice selects NEON and the x86_64 slice selects the scalar implementation.
Both are built with floating-point contraction disabled. No SME support is required.

## Timing and scores

- A normal run creates one worker pool. It measures the selected thread count for 10 s, waits 10 ms, then measures one thread for 10 s. Selecting one thread still produces two distinct phases. There is no normal warmup.
- Workers draw single rows of the same 1024 × 1024 workload. The kernel scales the supplied pixel coordinates. A per-row lock protects shared output if workers wrap around; idle workers wait at the phase barrier. Only completed rows count.
- Cumulative work and elapsed monotonic time are published together. Approximately every 20 ms the driver emits a progress line. Single-thread live scores truncate to integers; multi-thread live scores use floating-point division. Final score is float32 completed rows divided by whole elapsed milliseconds, multiplied by the project's fixed 256 display factor. The denominator includes the last active worker's completion. Display rounding is independent of the recorded result.
- Both the AppKit view and the driver use [References.h](Sources/References.h). The comparison is 100 × local score / selected reference. Changing the reference does not rerun or recalibrate a measurement.
- A cancelled or failed normal run discards partial results. A 60 s watchdog applies to normal runs. Stress uses one unscored map, then repeats four-second rounds until stopped, without replacing the previous result.
- The scalar and NEON implementations have different throughput. Operating system scheduling, instruction selection, the work unit and the benchmark protocol differ from official CPU-Z. These are CPU-reZ results, not CPUID Validator scores. Do not treat a Rosetta run as an Intel hardware measurement.

## Offline references

- Indices 0–12 are the original [WoA entries](../CPU-reZ/cpuz_bench_ref.h), ending at Altra Max. X Elite remains the default (11).
- Indices 13–49 are the 37 Windows X86 references from [CPU-Z 3.02.1 for Windows, English ZIP](https://download.cpuid.com/cpu-z/cpu-z_3.02.1-en.zip), Bench 17.01.SSE. The x32 and x64 lists agree on order, processors and both scores. These are built-in comparison values, not submitted results or averages from the Validator. The macOS package does not contain Windows executables.
- The menu shortens names and adds the X86 platform suffix. The source label “i7-7900X” is displayed as Core i9-7900X. For the Ultra 7 155H the source label specifies 16C/22T but its numeric field is 24; the table uses 22. Neither correction changes the reference scores, nor does the selection change the number of local workers.

## Reproduction

From the repository root after building:

```sh
BENCH=build/CPU-reZ.app/Contents/Resources/rez_bench
"$BENCH" 2 11 --sequence --quick
"$BENCH" 2 11 --sequence
sh macOS/test.sh
build/CPU-reZ.app/Contents/MacOS/CPU-reZ --self-test build/review/gui/result.json
```

The first positional argument is the number of workers (1–1024); the second is the zero-based reference index (0–49). Without `--sequence` the driver runs a single configuration. `--quick` uses 250 ms phases for diagnostics only. `--stress` cannot be combined with either flag. The application calls only the backend matching its architecture.
