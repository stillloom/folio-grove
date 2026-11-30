# Model scan performance

`scripts/scan-performance REF_A REF_B [PAIRS]` compares optimized, archived
source trees without changing the working checkout. It requires a pre-existing
local Kev `kev-latest` runtime on `127.0.0.1:8009`; it neither downloads a model
nor starts a service.

```sh
scripts/scan-performance 0157919 6c1367a 5 | tee /tmp/grove-scan-perf.json
```

Each trial uses only a fresh disposable directory containing two text files and
one PNG rendered with `Invoice 2048`. The injected test driver verifies from
the timed cold scan that Vision OCR reads the PNG, that all three rows come
from Kev responses (their reasons begin `Kev scored`), and that cold, warm, and source-switched rows have
the same source identities and stamps. A failed assertion, missing local model,
or unavailable OCR fails the run instead of producing a timing.

For revisions with `ScanSession`, a trial times:

- **cold**: a first Kev scan in a new session;
- **warm**: a second Kev scan in that same session (which must reuse exactly the
  cold proposals); and
- **switch_kev**: a Kev scan after a built-in-reader scan on the same session,
  proving cache invalidation and a second real Kev pass.

The wrapper runs at least five pairs and alternates order A/B then B/A to avoid
system drift favouring either ref. It prints every trial plus median and range.
It uses release test builds and captures `uptime`. It requires `ScanSession` on
both sides; early revisions such as `f5b1ad2` need a separate cold-only driver
and never receive fabricated warm or switch numbers.

## Paired result: `0157919` vs `6c1367a`

Measured 2026-11-30 on the 14-core Apple-silicon host with a real local
`kev-latest` service. Five alternating pairs (A/B, then B/A) ran optimized
archived sources. The load average captured after the run was `4.60 3.56 3.59`.
Every one of the ten trials scanned three disposable rows, included the rendered
OCR PNG, and produced three `Kev scored` responses. Warm rows exactly matched
cold rows; the post-switch rows preserved the cold rows' original names and
stamps.

| Ref | Cold ms, median (min--max) | Warm ms, median (min--max) | Kev after reader switch ms, median (min--max) |
| --- | ---: | ---: | ---: |
| `0157919` | 339.0 (324.4--7,508.0) | 0.481 (0.430--0.597) | 100.4 (89.1--102.0) |
| `6c1367a` | 340.4 (320.3--12,473.4) | 0.317 (0.287--0.373) | 98.5 (85.3--104.5) |

Verdict: **no measurable cold or reader-switch regression**. The medians are
within the normal spread of this shared, model-backed host, while each cold
series contains one several-second runtime outlier. Warm scans are materially
faster because `ScanSession` returns the verified cached proposals; the
candidate's 0.16 ms median difference is too small to attribute confidently.
The complete machine-readable report was emitted during the run rather than
committed, because it includes transient host timing data.

## Scan experiments on November 30, 2026

Each comparison used release builds on the same Apple silicon Mac and five
alternating pairs. The baseline reader is the one shipped at `c1b9a93`.
A cold scan starts a fresh scan session. A warm scan immediately rescans the
same files in that session. The OS file cache was left enabled.

| Workload and change | Baseline cold | Candidate cold | Baseline warm | Candidate warm |
| --- | ---: | ---: | ---: | ---: |
| 2,400 text files, cache the displayed order | 137.4 ms | 141.1 ms | 99.5 ms | 98.1 ms |
| 24 text files, increase concurrent Kev requests from three to six | 683.6 ms | 669.1 ms | 3.06 ms | 3.18 ms |

The built-in workload created 1,200 invoice files and 1,200 itinerary files.
The candidate reused its ordered rows when all source stamps and the reader
were unchanged. Both scans had to return all 2,400 original names in the same
order. Warm baseline trials ranged from 96.8 to 114.2 ms, and candidate trials
ranged from 94.4 to 103.5 ms.

The Kev workload used 12 invoices and 12 itineraries and verified that every
cold proposal came from the local model. Cold baseline trials ranged from
647.9 to 905.0 ms, and candidate trials ranged from 655.6 to 847.9 ms.
The existing three-file OCR benchmark cannot exercise six concurrent requests.

Neither experiment produced a consistent gain large enough to justify
retaining more cached state or doubling the potential number of simultaneous
image reads. Both were discarded.
