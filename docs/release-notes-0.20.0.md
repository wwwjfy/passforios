# Pass Go 0.20.0 — rebuilt from the ground up

Your passwords, keys, git settings and passcode carry over; nothing to set up again.

## New look

- All screens redesigned with native iOS controls: password list, details, editor, settings and key import.
- New progress overlay during sync, clone and copy; the app can't be tapped while it runs.

## Sync (new git engine)

- Git now runs on libgit2 1.9.8 with up-to-date SSH and TLS.
- A rejected SSH key no longer makes you re-enter its passphrase.
- Clearer errors for unreadable or encrypted SSH keys.
- "Sync Repository" is available in the Shortcuts app; existing Siri shortcuts keep working.

## Encryption

- Updated OpenPGP library (GopenPGP 2.11.1).
- Key import checks the keys before saving them, and keeps your old keys if the import fails.
- Stores with several keys: passwords can still be decrypted with any of your keys.

## Fixes

- If a sync changes a password while you edit it, saving asks before overwriting the change.
- Renaming a password onto an existing name is blocked.
- A renamed password can be edited again right away.
- AutoFill always finishes, even when decryption fails.
- One-time codes copied from a notification clear from the clipboard like other copies.
- HOTP counters only advance once the change is saved.
- Picking a search result closes the search.

## Removed

- Website icons in the password list.
- The share-sheet extension that filled logins from Safari's share menu; use AutoFill instead.
