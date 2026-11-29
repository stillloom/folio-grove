# Local reader launchers

Folio Grove offers optional local readers without treating their download or runtime as part of ordinary filing.

## Sub-features

- `readers.model-sheet`: open the Local reader sheet and select an engine.
- `readers.kev-launcher`: start the bundled Kev launcher from the app.
- `readers.qwen-download`: request a local Qwen download through Ollama.
- `readers.evaluation`: score the built-in reader or Kev on labeled synthetic files, including rendered images that require OCR.

## How to get to it (user POV)

- In the app sidebar, select the button labeled with the current engine.
- In the Local reader sheet, choose **Start Kev runtime**. The packaged app opens its launcher in Terminal so download progress and errors are visible.
- In the same sheet, choose **Download Qwen 1.5B via Ollama**.

## Driving it with control-grove

Preconditions: `scripts/package-app` has finished and `scripts/control-grove doctor` identifies the current executable.

- Verify package presence: `test -x "dist/Folio Grove.app/Contents/Resources/serve-kev.command"`; expect success.
- UI proof: open the Local reader sheet and capture the Kev launcher button.
- Kev runtime: only with `uv`, Git, Apple silicon, network access for its first-run download; choose the button and verify a process listens on `127.0.0.1:8009`.
- For the evaluation, run `scripts/evaluate-reader --reader builtin --split dev`. With Kev already serving, run `scripts/evaluate-reader --reader kev --split heldout` twice. Expect a successful exit, one prediction per fixture, and the same shelf decisions on both runs. The JSON report records the binary, corpus and model used. A missing runtime or unreadable OCR fixture must make the Kev command fail.
- In the app, scan a disposable folder, then switch reader engines and scan again. The second scan may reuse the local text/OCR extraction for unchanged files, but it must ask the newly selected engine for a fresh decision. Edit or remove a file between scans and verify its proposal changes or disappears.

## Gotchas

- Starting Kev downloads a pinned external runtime and weights on first use; report that prerequisite instead of claiming it ran offline.
- Qwen requires an already-running local Ollama installation.
- Do not use another process listening on port 8009 as proof that this app launched Kev.
