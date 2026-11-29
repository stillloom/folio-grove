# CLI performance measurement

This records a narrow, reproducible CLI measurement. It does not measure the
app UI, a model-backed scan, or whole-application performance.

## Workload

`scripts/benchmark BINARY 5000` creates a fresh directory of 5,000 small text
files. It invokes the built-in (`--dry-run`) scan once, then applies its emitted
plan and undoes the batch. Scan, apply, and undo are timed as independent CLI
processes using Python's monotonic `perf_counter` clock. It reports the proposal
count, verified file counts for apply and undo, and command failures alongside
the timings.

Every round checks that apply produces exactly the planned relative filenames
with byte-identical contents, and that undo restores the original relative
filenames and byte-identical contents. The history journal is intentionally
excluded from that file map because it is expected bookkeeping.

Build both release binaries. The baseline command extracts the requested commit
with `git archive` into a temporary source tree, so it neither changes this
checkout nor depends on a pre-existing executable or a fixed temporary path:

```sh
scripts/benchmark build-baseline /tmp/grove-before f5b1ad2
scripts/toolchain swift build -c release --product grove
scripts/benchmark /tmp/grove-before 5000
scripts/benchmark .build/release/grove 5000
```

For a comparative performance claim, alternate at least five trials per side
and report each side's median and min--max. The result below is deliberately a
single verified baseline sample and three final samples: that is sufficient to
show the journal-write limit and the final-run variation, but is not a
statistical before/after comparison.

## Result: 5,000 files, release CLI

Measured 2026-11-29 on a 14-core Apple-silicon macOS host. The one-minute load
average before the run was 3.10. The baseline was
`/tmp/grove-before`, rebuilt from `f5b1ad2eb08fad82037868d018a6a884d1ba2785`;
the final binary was `.build/release/grove` from
`c10143f`.

| Binary | Samples | Scan seconds | Apply seconds | Undo seconds |
| --- | ---: | ---: | ---: | ---: |
| Base `f5b1ad2` | 1 | 0.655 | 54.088 | 54.876 |
| Final `c10143f` | 3 | median 0.348 (0.340--0.660) | median 0.573 (0.556--0.627) | median 0.518 (0.497--0.548) |

The base sample and all three final samples reported `entries`,
`scan_proposals`, `apply_verified_files`, and `undo_verified_files` as 5,000,
with `command_failures` as 0. The final samples respectively reported:

```json
{"apply_seconds":0.626540,"scan_seconds":0.659933,"undo_seconds":0.547729}
{"apply_seconds":0.572861,"scan_seconds":0.340468,"undo_seconds":0.518415}
{"apply_seconds":0.555564,"scan_seconds":0.347587,"undo_seconds":0.496997}
```

This is a verified limit demonstration, not a statistically defensible
before/after comparison: the base has one reported sample and the run order is
not interleaved. The changed journal-write pattern explains the approximately
54-second base apply/undo timings versus the sub-second final timings. Scan did
not materially improve under this workload, as expected.

The expected changed limiter is journal serialization and atomic journal writes:
the base writes the growing batch after each move, while the final CLI writes it
once before apply and once after a completed undo. Do not generalize any observed
change to scan or app performance without measuring those paths separately.
