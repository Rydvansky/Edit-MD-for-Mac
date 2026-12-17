# Edit MD for Mac

A minimal native macOS Markdown viewer and editor for offline local files. No Electron, no server, no network requirement.

Current version is stored in `VERSION`.

![Screenshot](Edit-MD-for-Mac-3.png)

![Screenshot-dark](Edit-MD-for-Mac-2.png)

![Screenshot-info](Edit-MD-for-Mac-1.png)

## Features

### Files

- Opens `.md`, `.markdown`, `.mdown`, `.mkd`, and `.txt` files.
- Detects changes made outside the app. If local edits are pending, it shows a comparison and lets you apply the disk version or keep your edits.
- ⚠️ Reloads the document automatically when the file changes and there are no local edits.

- Command-T creates an empty tab. Command-N opens an empty window. Command-1 through Command-9 select a tab by position. Opening a group of files defers background editors until selected.
- Opening another file adds a native macOS tab. Drag the tab out to create a separate window. Opening the same file again selects it.

### Recovery

Choose **Edit MD for Mac → Storage & Recovery…**. Open Draft restores a checkpoint in a separate, unsaved document. Export Text extracts the readable text. Preview checkpoints include the editor model and source. Code checkpoints contain the current source text. Checkpoints may contain sensitive document content. Delete obsolete copies in Finder after checking your work.

After about a minute, older background tabs can release their WebKit pages. Each window keeps its active tab and a recent tab warm unless macOS signals memory pressure. Undo history and layout are temporarily written to the session cache. Unsaved changes also require a recovery checkpoint before release. Tabs stay awake if the state cannot be restored safely. The Storage & Recovery panel lists both locations.

### Editor

- Use Command-C for plain text in Preview and Command-Shift-C for Markdown. Double-click a table divider to fit a column. Manual widths are temporary by default. Enable **File → Remember Column Widths in Document** in Preview to persist them.
- Includes a Markdown guide and a demo document.
- Offers two document modes: Code and Preview.
- Format headings, text, links, lists, and tasks through the interface or with Markdown syntax.
- Create quotes, callouts, collapsible sections, and tables through the interface or with Markdown syntax. Add table rows and columns, and resize columns.
- Supports images, code blocks, Mermaid diagrams, Kanban boards, table boards, and whiteboards.
- Use Edit → Find in Page (⌘F), navigate with Page Content (⌘⇧O), and inspect the document structure map.
- Use View → Read Only to lock Preview and Code. Copy Page Content and Copy File Path are in Edit. Open from Clipboard, Duplicate, Show in Finder and Export are in File.

### Display and export

- Choose a light, dark, or system theme.
- Change the font, text size, and page width.
- Set line wrapping in Code, use dark themes for code blocks and diagrams, collapse long code snippets, and enable smart typography.
- Export a document to HTML or PDF.
- The built-in palette, highlights, underline and optional widths use a trailing `edit-md:v1` comment. Use **File → Export → Clean Markdown…** to write a separate copy without this record. Choose whether to convert styled text to bold. Existing author HTML, comments and board markers stay in the document.

## Download And Install

For end users, download the latest `Edit MD for Mac-vX.Y.Z.dmg` or `Edit MD for Mac-vX.Y.Z.zip` from GitHub Releases.

For normal installation, open the `.dmg` and drag the app into `Applications`.

⚠️ `I'm not apple-sertified developer, so your macOS will block the installation until you give the permission in System Settings - Privacy & Security section` or `you can download the source of the app (from github) and ask your AI to pack the app for you`.

## Requirements For Building

- macOS 13 or newer
- Swift toolchain from Xcode or Apple Command Line Tools

End users do not need Xcode to run the packaged `.app`. They only need the final app bundle.

## Versioning

The project version is stored in `VERSION`.

Release files include the version in their names:

```text
Edit MD for Mac-vX.Y.Z.zip
Edit MD for Mac-vX.Y.Z.dmg
```

The current version is **2.1.19**. Packaging writes VERSION to both `CFBundleShortVersionString` and `CFBundleVersion` in the macOS app bundle.

## Build Commands

```bash
swift build -c release
```

Run the executable directly:

```bash
.build/release/EditMDForMac
```

Open a file from Terminal:

```bash
.build/release/EditMDForMac /path/to/notes.md
```

## Package As `.app`

```bash
chmod +x scripts/package_app.sh
./scripts/package_app.sh
```

The app bundle will be created here:

```text
dist/Edit MD for Mac-vX.Y.Z.app
```

The script also creates a Finder-friendly archive:

```text
dist/Edit MD for Mac-vX.Y.Z.zip
```

It also creates a drag-to-install disk image:

```text
dist/Edit MD for Mac-vX.Y.Z.dmg
```

For normal installation, open the `.dmg` and drag the app into `Applications`. For versioned releases, the app bundle name includes the version, for example `Edit MD for Mac-v2.1.19.app`.

## Unsigned Local Build

Use this for personal/offline use on your own Mac:

```bash
./scripts/package_app.sh
open "dist/Edit MD for Mac-vX.Y.Z.app"
```

This creates a local ad-hoc signed app bundle, which keeps macOS resource validation happy but is still not Developer ID notarized.

If macOS warns because the app is not from an identified developer, allow it manually in **System Settings &gt; Privacy & Security** or right-click the app, choose `Open`, then confirm. This is expected for local builds and is not an app bug.

## Contributing

Contributions are welcome. See `CONTRIBUTING.md`.

## License

MIT License. See `LICENSE`. Third-party components are listed in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
