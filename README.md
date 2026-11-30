# Folio Grove

Folio Grove is a local-first macOS filing desk. Choose a folder, review proposed names and collections, then move only the files you approve. It keeps local batch history so a filing operation can be undone.

![Reviewing suggested names and collections for a sample folder](docs/images/grove-workspace.png)

## Run it

Requires macOS 14+, Xcode, and Swift 6.

```sh
git clone https://github.com/stillloom/folio-grove.git
cd folio-grove
scripts/control-grove open
```

The packaged app includes `serve-kev.command` in Resources. In the Local reader sheet choose **Start Kev runtime**. Kev runs only on `127.0.0.1:8009`; its first launch downloads its pinned runtime and model weights, and needs `uv`, Git, and Apple silicon.

Choose **Try sample files** for a disposable practice folder. **Overview** groups the proposed destinations and shows sample filenames in each. Select a card to compare original and proposed filenames side by side, change a destination, or open Quick Look. Choose **Sort** to review the count before moving anything. In History you can restore one file or the entire batch.

**Find duplicates…** compares the contents of files in the current preview. Search in the Inbox also matches text already extracted locally from documents and images.

## Review from Finder

Select one or more local files from the same loose-file folder in Finder, then choose **Services → Review Selected Files in Folio Grove**. Grove opens that folder and shows only the files you selected; it proposes names and collections, but does not move anything until you confirm **Move selected…**. The service rejects folders, aliases, downloads that are not available locally, project folders, and selections that span folders.

The **Workspace** menu lists keyboard shortcuts. Use ⌘0 for Overview, ⌘1 for Inbox, ⌘2 for Needs review, and ⌘3 for History. While editing a filename, press ⌘L to choose its collection or ⇧⌘Return to toggle its selection. Press ⌘Return to review the selected files before moving them. In History, clear the search and press ⌥⌘Z to undo the latest batch.

## Watch a folder

Choose **Watch folder for arrivals** to bring settled files into the review list. This preserves edits to unchanged files. Switching folders or closing the app stops the watch.

**Automatically file safe arrivals** is a separate opt-in. Only new files with a recognizable finance or travel heading and supporting details qualify. Existing files, uncertain suggestions, and model-generated titles stay available for manual review. Files that settle together appear in History as one **Auto-filed** batch. Undo restores the files and keeps them in review.

## Command line

`grove` exposes reviewable JSON operations. A scan is non-mutating; inspect or edit its generated plan before applying it.

```sh
scripts/control-grove doctor
scripts/control-grove scan /path/to/files --dry-run > /tmp/grove-plan.json
scripts/control-grove apply /path/to/files /tmp/grove-plan.json
scripts/control-grove history /path/to/files
scripts/control-grove undo /path/to/files
```

## Verify

```sh
scripts/check
```

To evaluate the reader, run `scripts/evaluate-reader --reader builtin --split dev`. With Kev already running, use `--reader kev`. The evaluator scans synthetic text files and rendered images in a temporary folder. It prints a JSON report with each expected and predicted shelf. See the [evaluation results and reproduction commands](docs/reader-evaluation.md).

The user-path recipes and proof bar live in [`.cursor/skills/verify-grove/`](.cursor/skills/verify-grove/SKILL.md). Default operator prompt:

```text
/poteto-mode <task> and verify using /verify-grove
```

If the task is unclear, use `/reframe`, then `/sharpen`, before changing code.

## Privacy and safety

Folio Grove reads the chosen folder locally. It does not upload file contents. Optional Qwen and Kev readers require separately started local runtimes; network access is limited to their first-run downloads. Review every proposal before moving files.

## License

MIT. See [LICENSE](LICENSE).
