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
