# Dayleaf design system

Dayleaf uses the native macOS look (owner decision, 2026-11-21): system font, system colours and accent, native
controls, and the Macloving main-window profile. Tokens live in `App/Sources/Design/DesignSystem.swift`; the window
shell in `App/Sources/Design/MainWindow.swift`.

## Main window

- Hidden title bar. The window background is an `NSVisualEffectView` (`.sidebar`, behind window, follows the
  window's active state). The sidebar and the margins around the container are one continuous surface.
- Sidebar: 228 pt, fixed, always visible (no Hide Sidebar). Drawn with a `ScrollView`; content starts 46 pt from
  the top with 12 pt side padding. Rows are 28 pt with 8 pt continuous corners, 14 pt symbols in an 18 pt column,
  an 8 pt gap and 13 pt labels; headings are 11 pt semibold, secondary. The days-written note is pinned at the
  bottom in a safe-area inset.
- Container: `controlBackgroundColor`, 12 pt continuous corners, 12 pt margin on top, right and bottom, a 2 %
  black shadow (radius 5, y 1). It holds the top bar, then the list and the page (or the Year view).
- Top bar: 14 pt top and sides, 10 pt below. Leading: the place (headline) and the journal or result count
  (subheadline). Trailing: New Entry (`.glassProminent`, capsule; the screen's one main action), a glass group with
  Today and Lock, and the glass search field. Typing in the field switches to Search; Go › Search (⌘F) focuses it.
- Windows without a sidebar (setup, lock, a problem) use the container with a 28 pt strip above it for the
  traffic lights.

## Settings

A 200 pt category sidebar on the window material with working search under the traffic lights, the shared compact
row, and a compact leading page title. Settings are grouped in rounded cards sized to their content, with notes
below each card and native switches, buttons, segmented and pop-up controls.

## Type

The system font in four sizes: 11 (captions, section labels), 13 (almost everything), 15 (sheet titles), 22 (the
page's date, lock and setup titles, large numbers). Entries are the person's writing and are set in New York, the
system serif, in the editor, quick entry and print.

## Colour

System colours only: `windowBackgroundColor`, `controlBackgroundColor`, `labelColor` and its secondary and
tertiary levels, `separatorColor`, `quaternaryLabelColor` for hover, `controlAccentColor` for selection and the
main action, `systemRed` for destructive actions, `systemOrange` for stars and `findHighlightColor` (with black
text) for search matches. Journals keep a colour each, mapped to system colours (green, teal, orange, purple,
yellow, grey).

## Icons and controls

SF Symbols throughout (`GlyphName.symbol`). Buttons are `.borderedProminent`, `.bordered` and `.borderless`;
switches, check boxes, text fields and segmented controls are the native ones. Sheets and alerts are native.
Liquid Glass is used only on top-bar controls, the notice toast and the job bar.
