# Watched arrivals

## Sub-features

Review-only monitoring, stable arrivals, automatic batch filing, edit preservation, per-folder history, undo and interruption.

## How to get to it (user POV)

Choose a folder and enable **Watch folder for arrivals**. Enable **Automatically file safe arrivals** separately to file future confident arrivals. Find those batches in **History** under **Auto-filed**. Choosing another folder turns both controls off.

## Driving it

1. Open an empty disposable folder in the packaged app and enable watching. Add a text file. After two unchanged observations, check that it appears in the inbox and remains on disk. Rename its proposal and deselect it.
2. Enable automatic filing. After the baseline is captured, write three text files together. Give two distinct invoice headings such as `Invoice #107` and `Invoice #108`, each followed by a second line `Amount due $45.00`. Give the third both an invoice heading and the words `Hotel reservation`.
3. Verify that the two invoices land in Finance in one automatic batch. The mixed document stays at the root. The initial proposal retains its edited name and selection.
4. Undo the batch. Check the two original paths and content hashes, then add another confident invoice. Only the new invoice should move. Use the CLI history command to confirm batch membership independently.
5. Stop watching and verify a new file stays at the root. Switch folders, confirm both controls are off and verify history is scoped to the selected folder. Close the watched workspace and create a final file to verify that monitoring stopped.

## Gotchas

The active watcher polls at two-second intervals. A completed-looking file can still receive a later write, so moves recheck the observed fingerprint and protect existing destinations. Scans and watcher snapshots share one direct-folder listing; hidden files (including Finder-hidden entries), partial downloads, symlinks and unavailable cloud files are skipped. Existing files form a fresh baseline whenever automatic filing is enabled or a batch is undone. Kev must agree with the built-in classification. Qwen-generated suggestions require manual review.
