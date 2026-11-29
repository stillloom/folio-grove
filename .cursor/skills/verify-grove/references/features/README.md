# Folio Grove feature map

This is the maintained map for user-facing verification. Update the matching feature file in the same change as any user-visible behavior.

## Baseline preconditions

- Use a newly created disposable folder under `/tmp`; never use personal files.
- Package the app with `scripts/package-app` and run `scripts/control-grove doctor` first.
- Keep `scripts/control-grove` as the command entry point. Its output identifies the checkout used for the run.
- For CLI mutation flows, save the exact proposal JSON before changing it.

## Proof and skip reporting

- Capture action plus result, not merely an open app window.
- Prove moves and undo with a second filesystem listing or History view.
- Include feature ID, command or UI entry point, stdout/stderr/exit status, and screenshots where the recipe calls for them.
- If a feature cannot run, report the attempted command and missing prerequisite. Do not mark it covered by another feature.

## Full-sweep order

1. [Workspace and proposals](workspace.md)
2. [Reviewed filing and history](filing-history.md)
3. [Local reader launchers](local-readers.md)
4. [Watched arrivals](watched-arrivals.md)
