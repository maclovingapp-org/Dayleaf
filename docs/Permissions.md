# Dayleaf: capabilities and permissions

Dayleaf is sandboxed and asks for nothing at launch. This table matches `App/Resources/Dayleaf.entitlements`
(generated from `project.yml`) and `Info.plist`.

| Capability | Mechanism | Why | When it is asked |
|---|---|---|---|
| App Sandbox | `com.apple.security.app-sandbox` | Dayleaf only touches its own container and files you choose | Always on |
| Files you choose | `com.apple.security.files.user-selected.read-write` | Import, export, Save a Copy, inserting photos and files, saving the recovery key | Only through Open and Save panels or drag and drop |
| Printing | `com.apple.security.print` | Print an entry or a date range | When you print |
| Keychain item for Touch ID | `keychain-access-groups` = `<team>.com.macloving.dayleaf` | Keeps the journal key in the data protection Keychain behind Touch ID (`.biometryCurrentSet`) | Only when you turn on Unlock with Touch ID |
| Touch ID | `NSFaceIDUsageDescription` (LocalAuthentication) | Unlocks the journal | When you unlock with Touch ID |
| Notifications | User Notifications (no entitlement) | The optional daily reminder | Only when you turn the reminder on |
| Global shortcut | Carbon `RegisterEventHotKey` | Opens quick entry from any app | Never: needs no Accessibility or Input Monitoring permission |
| Updates | Sparkle via MaclovingKit, with `SUEnableInstallerLauncherService` and `SUEnableDownloaderService`; `com.apple.security.temporary-exception.mach-lookup.global-name` for `com.macloving.dayleaf-spks` and `-spki` | Sparkle's documented setup for sandboxed apps: its XPC services download and install, so the app itself has no network entitlement | Update checks only |
| Hardened Runtime | `ENABLE_HARDENED_RUNTIME` | Required for notarization | Always on |

## What Dayleaf does not use

- **No network** from the app process. There is no `com.apple.security.network.client` entitlement; your journal is
  never sent anywhere. Sparkle's downloader service fetches the update feed.
- No Accessibility, Input Monitoring, Screen Recording, Full Disk Access, Contacts, Location, Camera or Microphone.
- No launch at login (not needed: the menu bar item runs while Dayleaf is open).
- No analytics, accounts or telemetry.

## Where data lives

- The journal: `~/Library/Containers/com.macloving.dayleaf/Data/Library/Application Support/Dayleaf/Library/`
  - `library.json`: format version, key-derivation settings, the wrapped master key (by passphrase and by
    recovery key), a key check, and the public key for quick notes written while locked. No journal content.
  - `contents.dlf`: journals, templates and prompts (encrypted).
  - `Entries/<id>.dlf`, `Attachments/<id>.dlf`: one encrypted file each (AES-256-GCM, the file's identity
    authenticated).
  - `index.dlf`: the encrypted search index.
  - `History/<entry id>/<time>.dlf`: up to 30 earlier versions per entry.
  - `Inbox/<id>.dlq`: quick notes written while locked, sealed with HPKE (X25519, ChaCha20-Poly1305) until unlock.
  - `Recently Deleted/`: deleted entries for 30 days. `Damaged/`: files Dayleaf couldn't read, set aside unchanged.
- Settings: `~/Library/Containers/com.macloving.dayleaf/Data/Library/Preferences/com.macloving.dayleaf.plist`
  (window, lock, reminder and shortcut choices; no journal content).
- Touch ID key: the data protection Keychain, item "com.macloving.dayleaf.unlock", this Mac only.
- Decrypted copies opened in other apps: the container's temporary folder, removed on lock and quit.
