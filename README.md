<p align="center">
  <a href="https://macloving.app/apps/dayleaf"><img src="docs/icon.png" width="128" height="128" alt="Dayleaf app icon"></a>
</p>

<h1 align="center">Dayleaf for Mac</h1>

<p align="center"><strong>A private journal for your Mac: write about your day, add photos, and look back, all encrypted with your passphrase.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/dayleaf"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/dayleaf">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

A private, encrypted journal for the Mac with photos, a calendar, a year view, search, quick entry from anywhere and Touch ID unlock.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

Dayleaf is a journal for writing about your day. Each entry belongs to a day, and a day can have as many entries as you like. Headings, bold, lists, checklists, quotes and links appear formatted as you type, and photos sit in the page with a caption.

Looking back is gentle: a timeline, a calendar, a year where every day you wrote is a leaf, your starred entries, and what you wrote on this day in earlier years. Search finds any entry, with filters for tags, dates, stars and photos.

Everything is encrypted on your Mac with a passphrase you choose, and a recovery key opens it if you forget the passphrase. Dayleaf locks when your Mac sleeps or after a quiet while. Your journal never leaves your Mac.

Use it to:

- Write about your day in a calm, focused page
- Keep photos and notes together by date
- See what you wrote on this day in earlier years
- Jot a thought from any app without opening the window
- Keep your journal readable only by you

## Features

- **Formatting as you type:** Headings, bold, italic, lists, checklists, quotes and links show formatted while you write. Entries are stored as Markdown.
- **Photos in the page:** Drag, paste or insert photos and files into an entry. Photos appear in the page with a caption.
- **Journals, tags and stars:** Keep Personal, Work, Travel or your own journals, each with its colour. Add tags under the date and star the entries that matter.
- **Ways to look back:** Today, a timeline, a calendar, a year view where each day you wrote is a leaf, and On This Day from earlier years.
- **Search with filters:** Find any entry with Command-F and narrow the results by tag, dates, starred entries or photos.
- **Quick entry from anywhere:** Press Control-Option-Command-J in any app for a small writing panel. It works while Dayleaf is locked, and the note joins your journal when you unlock.
- **Encrypted with your passphrase:** Every entry and photo is encrypted on your Mac. Unlock with your passphrase or Touch ID, and keep a recovery key in case you forget.
- **Templates, prompts and a reminder:** Start an empty page from a template or a prompt you can edit, and turn on an optional daily reminder at a time you choose.
- **Import, export and print:** Import a folder of Markdown or text files. Export to Markdown with attachments, JSON or PDF, and print an entry or a date range.
- **Version history and Recently Deleted:** Go back to up to 30 earlier versions of an entry. Deleted entries stay in Recently Deleted for 30 days.

## Install

1. [Download Dayleaf](https://macloving.app/download/dayleaf) from macloving.app.
2. Open the disk image and drag Dayleaf to Applications.
3. Open it. Dayleaf checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- Touch ID unlock needs a Mac or keyboard with Touch ID.

### Permissions

| Permission | Why |
| --- | --- |
| Notifications | Asked only when you turn on the daily reminder, so Dayleaf can remind you to write. |
| Touch ID | Used only if you turn on Unlock with Touch ID, to unlock your journal with your fingerprint. |

## Privacy

- **Network:** Dayleaf itself has no network access. The only connection is the check for app updates.
- **Your data:** Your journal stays on your Mac, encrypted with a key protected by your passphrase. No accounts, no analytics, no tracking. Without your passphrase or recovery key, nobody can open it, including Macloving.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### What happens if I forget my passphrase?

When you set up Dayleaf you get a recovery key. Use "Forgot your passphrase?" with that key to set a new passphrase. Without the passphrase or the recovery key, the journal cannot be opened by anyone.

### Does Dayleaf sync between Macs?

No. Your journal stays on this Mac. You can export it to Markdown, JSON or PDF at any time.

### Can I bring in entries I wrote elsewhere?

Yes. Dayleaf imports a folder of Markdown or plain text files, and the ZIP export of a popular journaling app.

### Is Dayleaf free?

Yes. Dayleaf is free, with no account or sign-in.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/Dayleaf.git
cd Dayleaf
open Dayleaf.xcodeproj
```

Pick the **Dayleaf** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/Dayleaf/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## License

Dayleaf is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and Dayleaf names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
