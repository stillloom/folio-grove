# CLI performance measurement

## Production source size

The first implementation commit is `f5b1ad2`. The denominator includes every Swift file under `Sources/` and the executable `scripts/serve-kev` shipped in the app bundle. It excludes tests, build tools, benchmarks, documentation and generated products at every revision.

| Revision | Physical lines | Nonblank lines | Bytes |
| --- | ---: | ---: | ---: |
| First implementation `f5b1ad2` | 499 | 475 | 29,482 |
| Before this pass `0157919` | 916 | 875 | 51,713 |
| After this pass `6c1367a` | 992 | 941 | 54,384 |

The 50% target would require at most 249 physical lines. This pass removed redundant workspace state updates and shared the filename check. The extraction cache and directory-relative history operations increased the total by 76 lines over the previous version. The JSON history format remains compatible with old batches.

To reproduce the physical count and byte size for any listed revision, set `rev` and run:

```sh
git ls-tree -r --name-only "$rev" -- Sources scripts/serve-kev |
  while IFS= read -r file; do git show "$rev:$file"; done | wc -lc
```

## Built-in scan, 2,400 text files

Five paired release trials alternated the starting revision on a Mac with an M4 Pro running macOS 15.3.1. The same local folder contained 400 of each of six synthetic documents: invoices, mixed finance/travel text, itineraries, drafts, French lists and bank statements. A process performed a first scan in a fresh `ScanSession` and immediately repeated it. SHA-256 hashes of the sorted-key JSON plans matched for all twenty timed scans. OS file caches stayed warm. Timings below are medians with min–max in parentheses.

| Operation | Before `0157919` | After `6c1367a` |
| --- | ---: | ---: |
| First scan | 151.51 ms (147.60–156.62) | 120.07 ms (118.78–128.71) |
| Repeat scan | 102.04 ms (99.77–103.58) | 85.88 ms (85.54–86.78) |

The same fixture in five alternating pairs of **CLI processes**, including startup and JSON output, took a median **338.27 ms** (328.58–819.99) at the original implementation and **159.11 ms** (150.43–170.02) after this pass. Original names, proposed names, shelves and explanations matched for all 2,400 rows. The original reader had no session cache.

The final implementation checks project markers and gathers visible entries from one listing. It prefetches the hidden flag. Eligibility is one `lstat` per candidate: a dataless cloud placeholder is rejected by its `SF_DATALESS` flag, without a separate Foundation request for download status. Local extraction and OCR can be reused when the reader engine changes. [Local model timings](scan-performance.md)

## Eligibility and history, 5,000 text files

Measured 2026-11-30 on the same 14-core Apple-silicon host. The baseline was
built from `b52558d`; the candidate was this branch. Both were release CLI
binaries. The folder held 5,000 files named `file-00000.txt` through
`file-04999.txt` and no history journal. Seven paired trials alternated the
binary order; the operating-system file cache stayed warm. Every scan returned
byte-identical JSON (SHA-256 `9fdb6b1370b434e98a1770eb1a48b42e8ab91c2170e198a92eee34f4d2fe7106`)
and every history command returned the same empty array.

| Operation | Baseline `b52558d` | Candidate |
| --- | ---: | ---: |
| `scan --dry-run` | 380.48 ms (350.90--981.33) | 190.72 ms (178.86--299.23) |
| `history` | 17.38 ms (16.83--18.94) | 4.92 ms (4.53--5.96) |

The scan no longer asks Foundation for every candidate's cloud download
status; the `lstat` in the fingerprint already rejects dataless placeholders.
The built-in reader also skips the post-classification stat, because no local
model call intervenes after the stamp was taken. `Library.history` now opens,
locks and validates the journal without enumerating the folder for project
markers; apply and undo still take the full loose-files gate. The journal
checks are unchanged: a regular, non-dataless, non-symlink file opened relative
to the locked directory.

`FolderWatch` runs the same eligibility function every two seconds. In the same
audit harness, eligibility over this 5,000-file folder fell from about 166 ms
to about 9 ms; including the shared directory listing, a snapshot falls from
about 176 ms to about 19 ms. The watch interval and refresh behavior are
unchanged.

## Image and scanned-page OCR

The built-in reader now asks Vision for `.fast` recognition instead of
`.accurate` when a PDF page has no text layer or an image is read. Both
settings produced the same shelf decisions and reasons on both checked-in
evaluation splits:

| Split | Accurate correct | Fast correct |
| --- | ---: | ---: |
| `dev` | 6 / 20 | 6 / 20 |
| `heldout` | 5 / 20 | 5 / 20 |

The full scan plans differed for two image fixtures, where `.accurate` kept
the typographic arrow in a proposed filename and `.fast` produced `->`. No
other proposed name, shelf, or reason changed. Reproduce with
`scripts/evaluate-reader --reader builtin --split dev` (and `heldout`) against
each binary.

Five-run medians on rendered test pages, measured with Vision directly:

| Page | Accurate | Fast |
| --- | ---: | ---: |
| 1600×500, two 96 pt lines | 65.04 ms | 18.54 ms |
| 1400×1800, 24 lines at 28 pt | 239.99 ms | 81.29 ms |

The evaluation corpus is small and its PNGs are clean typeset images. Inspect
the evaluation report before changing the recognition level again.

## Historical batch filing benchmark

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
