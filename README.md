# TELL for Mac

A native SwiftUI workbench for asking questions and examining the model activity behind an answer. Requires macOS 26 or newer and Xcode 26 with Swift 6.2 or newer to build.

## Run

    swift test -j 2
    ./Scripts/build.sh
    open dist/TELL.app

The build produces an ad hoc signed app and a ZIP. It has no third-party dependencies. The standard GitHub macOS runner tests and packages only the client. The archive is not notarized.

## Model options

- Apple on-device chat works on Macs with Apple Intelligence enabled and an available system language model. This mode streams text. It cannot report internal layers or TELL scores.
- The optional TELL adapter runs as a local executable through private pipes. The client looks for an executable or symlink named `Engine` in `~/Library/Application Support/TELL/`. The adapter, detector, checkpoints and research data are separate from this repository. Do not link an executable you do not trust.
- With a connected pilot, the network shows seven representative layers. Connections illustrate processing order. The grid shows 16 groups in each of 28 layers. Select a layer to see its RMS activity. Drag across the score history to inspect a token or use Replay.
- The pilot buffers generated text. The optional recheck sends a written warning and gives the model one more attempt. A warning on the first draft remains visible after a successful retry. A partial score is exploratory. Neither a score nor a release guarantees accuracy.

Chats and activation summaries are saved locally. A held draft can be inspected only while available in the adapter. Inspected text is excluded from saved history, follow-up context and Markdown export. Do not share a transcript without checking its contents.

## Shortcuts

| Command | Action |
| --- | --- |
| Return / Shift-Return | Send / new line |
| ⌘N / ⌘K | New chat / search history |
| ⌘L / Esc | Focus composer / stop generation |
| ⌥⌘B | Toggle model activity |
| ⇧⌘R / ⌘I | Replay / inspect response details |
| ⇧⌘S | Export Markdown |
| ⌘, | Settings |

The welcome sky is an original Metal rendering. The icon and sky sources are in `Tools/`. The short, original interface sounds were generated with Sound and edited for timing and level. Mute them from the composer or Settings.
