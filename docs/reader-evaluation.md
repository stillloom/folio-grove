# Local reader evaluation

Run the same scanner used by the Mac app against 40 labeled synthetic files. Each split has 20 distinct files, including six PNGs rendered from text so that Vision must read the pixels. The files include receipts, travel records, personal notes, other documents and three cases per split whose expected shelf is **Needs review**. Fourteen languages appear across the two splits.

## Reproduce the run

On macOS with Xcode and Python 3, run the following from the checkout. For the Kev commands, start the local runtime first. The evaluator itself makes no downloads.

```sh
scripts/evaluate-reader --reader builtin --split dev
scripts/evaluate-reader --reader builtin --split heldout
scripts/evaluate-reader --reader kev --split dev
scripts/evaluate-reader --reader kev --split heldout
```

Each command renders files in a fresh temporary directory, runs a production `grove scan` and prints JSON. The report includes each decision, metrics grouped by expected shelf, language and format, and hashes identifying the inputs and binary. A missing proposal or a Kev run that skips inference fails the evaluation. To compare a previous release, use `scripts/benchmark build-baseline /tmp/grove-before <commit>` and pass `--binary /tmp/grove-before` to the evaluator.

## Measured results

Measured on an Apple silicon Mac running macOS 15.3.1 (24D70), with Swift 6.3.3 and the local MLX server reporting `jaredpalmer/kev-0.8b` in bfloat16 at temperature 2.3511. The shipping reader requires a score of at least 0.75 for a specific shelf.

| Reader | Split | Exact matches / 20 | Sent to review | Wrong specific shelf | Ambiguous cases sent to review / 3 |
| --- | --- | ---: | ---: | ---: | ---: |
| Built-in | Development | 6 | 0 | 14 | 0 |
| Kev | Development | 4 | 19 | 0 | 3 |
| Built-in | Held out | 5 | 0 | 15 | 0 |
| Kev | Held out | 4 | 19 | 0 | 3 |

An exact match includes a correct decision to request review. On the held-out set, Kev identified the Chinese itinerary, deferred all six images after OCR, and deferred 16 of the 17 files with a specific expected shelf. The built-in reader often fell back to Notes for text or Pictures for images. Both readers produced proposals only. The sample is small, and clean typeset PNGs exercise OCR without representing the range of real photographs or scans.

## What the comparison changed

The original reader at `96f1fdc` serialized the choices in varying orders. Two cold runs of the same binary changed one shelf decision in each split. Sorting the request keys made all 40 decisions and displayed scores repeat across cold scans.

We also tried changing the Finance and Travel criteria to emphasize a document's primary purpose and the review criterion to flag conflicting purposes or unclear mixed-language text. We froze that candidate before scoring the held-out files and tested both wordings with the same sorted order. The acceptance criterion required more exact matches and zero new wrong specific shelves. The candidate deferred all 20 files on both splits, dropping the correct itinerary in each. The app retains its original criteria and threshold.

Use the development split for further tuning. Introduce fresh held-out scenarios before using these published results to justify another change.
