# Working on Dayleaf

## What it does

- **Write.** Entries belong to a day; a day can have several. The editor keeps Markdown and shows it formatted as
  you type: headings, **bold**, *italic*, lists, checklists (click the box), quotes and links. Format from the Format
  menu or type the Markdown. Return continues a list; Return on an empty item ends it.
- **Photos and files.** Drag them into an entry, paste them, or use Format › Insert Photo or File (⇧⌘A). Photos
  show in the page with a caption.
- **Journals, tags and stars.** Personal, Work, Travel or your own, each with its colour. Tags under the date; ⌘D
  stars an entry.
- **Look back.** Today, a timeline, a calendar, a year where every day you wrote is a leaf, starred entries, and On
  This Day from earlier years. The sidebar notes how many days you wrote this month, never a streak.
- **Search** every entry (⌘F) with filters for tag, dates, starred and photos.
- **Templates and prompts** you can edit, offered on an empty page.
- **Private.** Everything is encrypted on your Mac with a passphrase you choose. Unlock with Touch ID; Dayleaf locks
  when the Mac sleeps or after a quiet while. A recovery key opens it if you forget the passphrase. Without either,
  nobody can open the journal, including Macloving.
- **Quick entry** from anywhere with ⌃⌥⌘J or the menu bar leaf, even while locked: the note is sealed and joins
  the journal when you unlock. The panel never shows earlier entries.
- **Daily reminder** at a time you choose (optional).
- **Import** a Day One export (.zip or folder) or a folder of Markdown or text files. **Export** to a folder of
  Markdown files with attachments, to JSON, or to PDF. **Print** an entry or a date range, typeset like a notebook.
- **Version history** for each entry (Entry › Version History, ⌃⌘H) and **Recently Deleted** for 30 days.

## Architecture

- `Packages/DayleafCore` (Swift package, no interface code): the model; line-based Markdown parsing shared by the
  editor, printing and export; the encryption envelope; the `Library` actor (one encrypted file per entry and
  attachment, encrypted contents and index, history, inbox, damaged-file handling); the search index; Day One and
  Markdown import; Markdown and JSON export; fixtures. Swift Testing tests with real fixtures.
- `App/` (SwiftUI and AppKit, Swift 6 strict concurrency):
  - `Editor/`: `MarkdownTextView`, a TextKit 2 `NSTextView` with Markdown as its text; `MarkdownStyler` restyles only
    the paragraphs an edit touched; photos are attachment views with captions.
  - `App/AppModel.swift`: phases (setup, locked, open), the index, navigation, throttled autosave.
  - `Services/`: Touch ID Keychain, lock monitor, reminders, global shortcut (Carbon), quick entry panel, printing,
    import and export.
  - `Design/`: tokens, drawn controls and glyphs (see docs/design-system.md).
- Encryption: a random 256-bit master key; PBKDF2-HMAC-SHA256 (600,000 rounds) from the passphrase and HKDF from the
  recovery key wrap it with AES-GCM. Files are AES-256-GCM with their identity authenticated. Quick notes while
  locked use HPKE. Details in docs/DECISIONS.md.

## Permissions and data

None at launch. Notifications only when the reminder is turned on; Touch ID only when you turn it on. No network
from the app; updates through Sparkle's sandbox services. Full table and data locations: docs/Permissions.md.

## Build and run

```bash
script/build_and_run.sh              # Debug build, launches the app
script/build_and_run.sh --fixtures   # with a generated sample journal (Debug only, never real data)
script/build_and_run.sh --release    # Release configuration
script/test.sh                       # core and editor tests
script/journeys.sh                   # the acceptance journeys in the running app (Debug)
script/snapshots.sh                  # light and dark screenshots of every screen (Debug)
```

Requires Xcode 26 or later and XcodeGen. The repository is on an SMB drive, so DerivedData lives in
`~/Library/Developer/Xcode/DerivedData/Dayleaf-local`.

## Troubleshooting

- **"That passphrase doesn't open this journal."** Passphrases are case sensitive. Use "Forgot your passphrase?"
  with the recovery key to set a new one.
- **Touch ID stopped working.** Adding or removing a fingerprint resets it, by design. Unlock with the passphrase
  and turn Touch ID on again in Settings › Privacy & Lock.
- **"Some files couldn't be read."** Dayleaf moved them, unchanged, to the `Damaged` folder in its journal folder
  (Settings › Import & Export › Show in Finder). Everything else is unaffected.
- **"Made by a newer version of Dayleaf."** Update Dayleaf; the journal has not been changed.
- **The quick entry shortcut does nothing.** Another app may use it; pick another in Settings › General.
- **No reminder.** Settings › Reminder shows whether notifications are allowed, with a button to System Settings.
