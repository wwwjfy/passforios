# Pass Go 0.20.1

## Passcode

- Changing the passcode asks for the current one first.
- If the device's keychain can't be read, the passcode lock is shown instead of skipped.

## iPhone Duo and iPad

- An opened settings screen stays open when the window gets narrower, for example when folding.
- Password details use a comfortable width on wide screens, also on iPhone in landscape.

## Fixes

- "Next" on a counter-based one-time password no longer overwrites a change a sync just brought in: it shows the new version, tap again for the code.
- After a failed save, saving again no longer asks to overwrite your own change, and the details show and copy what was written.
- Renaming a password that a sync just changed no longer asks to overwrite it, and shows the new content.
- If a sync deletes the password you are editing, the edit form stays open, so you can still copy your text; saving is refused.
