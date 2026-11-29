# Folio Grove agent guide

Goal: preserve local-first, review-before-move file organization. Fix root causes; do not add compatibility shims or prose-only rules for repeated mistakes.

Before handoff, run `scripts/check`. For user-path verification, read `.cursor/skills/verify-grove/SKILL.md` and update its matching feature map with the feature change.

| Rule | Enforcer |
| --- | --- |
| Core mutations must be covered by tests. | `scripts/toolchain swift test` in `scripts/check` |
| The local app bundle must be valid and signed. | `scripts/package-app`, `plutil`, and `codesign` in `scripts/check` |
| Kev launcher must ship in the bundle and be executable. | resource assertion in `scripts/check` |
| User-path recipes stay current. | review requirement; prose-only pending automated feature-map drift detection |

Do not commit generated `dist/` output or `.build/`. Do not publish, notarize, or upload a build without explicit authorization.
