# Authentication & Privacy

**English (UK)** · [简体中文](auth-and-privacy.zh-Hans.md)

Technical conventions for passcodes, biometrics, lock lifecycle, privacy covers, and strongly protected previews. See [PRODUCT.md](../PRODUCT.md) for product behaviour and [Import, Backup & Restore](backup-and-restore.md) for backup passwords.

## Session & authentication lifecycle

- `AppSessionViewModel` coordinates the active space, authentication requests, auto-lock, and interaction timing; `AppLockService` handles passcode verification and lock state; `VaultCryptoService` manages keys and cryptography. Authentication success and installing key material into the session are separate steps.
- Biometric requests are tracked on the session with `LAContext`, in-flight state, and a request ID; Keychain reads requiring system authentication must run off the main thread, and async results apply only if they still match the active request. Locking, entering the background, or passcode unlock immediately invalidates stale requests; active passcode lockout throttling blocks both automatic and manual biometric unlock at both service and session layers. Audit the full chain when changing authentication code and avoid adding duplicate auto-auth entry points.

## Space passcodes, keys & space deletion

- Each space has an independent random 256-bit DEK (used for media and encrypted manifests), wrapped via AES-GCM with a space-scoped SHA-256 derived wrapping key and stored in Keychain (`WhenUnlockedThisDeviceOnly`). Verification succeeds by unwrapping; plaintext passcodes are never stored. See [`VaultCryptoService.swift`](../SecurityFolder/Core/Services/VaultCryptoService.swift) for the exact encoding.
- Face ID / Touch ID stores a separate `biometryCurrentSet`-protected copy of the DEK; changing a passcode only re-wraps the DEK without re-encrypting media. The coercion passcode matches by digest and triggers emergency erasure. Local space keys and backup PBKDF2 keys are independent.
- Entering Privacy & Security requires verifying the current space passcode (first visit shows a delayed feature overview alert; `.vaultDidLock` dismisses immediately), reused by Passcode Management and Space Management sub-screens. Dynamic biometric routing (weekday schedules with post-midnight prior-day matching, Duo display split) uses neutral system prompt copy.
- **Deleting the current space** (requires verifying its passcode):
  - Single space: wipes keys, media directories, in-app `BackupFiles` and `BackupRecovery`, widget albums, and shared import queues (retaining purchased Pro status), disables camera disguise on non-Catalyst devices, and returns to onboarding.
  - Deleting Space B in a dual-space setup: removes only Space B's keys and directory, resetting biometric and widget routing (preserving `BackupFiles`).
  - Deleting Space A in a dual-space setup: promotes Space B's wrapped DEK and storage directory directly to Space A (preserving `BackupFiles`), transparently re-wrapping with Space A's salt on first unlock and normalising manifest path prefixes on load without re-encrypting media.
- **Icons, camera disguise & quick-entry isolation**:
  - Revoking Pro status or toggling off debug Pro automatically disables camera disguise and resets Pro app icons to default (retaining free colour-swapped classics).
  - Facade album images are stripped of EXIF/GPS and stored in the App Group, excluded from `.vault` backups, and cleared on emergency wipe; extension-side fields and descriptions stay neutral without revealing spaces or dual-space concepts. Space mappings for facade albums and Control Centre live only in main-app storage.
  - `SecurityFolder/Info.plist` declares the `privygallery://` URL scheme (merged with `GENERATE_INFOPLIST_FILE = YES`), with neutral camera/microphone usage descriptions. Tapping a populated facade album or Control Centre control to switch spaces locks the current space first and prompts with neutral copy for the target space, bypassing camera disguise without changing the default unlock space; tapping an unselected/empty widget as a Pro user on iOS / iPadOS locks straight into the disguise camera (showing a top-left back button when global disguise is off, and using a pure black camera cover when backgrounded).

## Screen privacy & strong protection boundaries

- Screenshot-triggered locking is controlled by `screenPrivacyProtectionEnabled`; "Lock on Flip Face Down" (iPhone / iPad only, off by default) monitors `UIDevice` orientation only whilst unlocked in the foreground and locks on the non-`.faceDown` → `.faceDown` edge (without automatic biometric retry), suppressed during backup export/restore.
- "Lock on Fold" (shown only when Duo hinge hardware is detected, off by default) observes `onHingeChange` in `AppRootView` and locks on the open → closed edge (ignoring transient `hinge == nil`); switching displays whilst awaiting Touch ID on the lock screen with display split enabled cancels the stale request and re-triggers for the active display.
- `hideContentDuringCapture` (on by default) controls the foreground screen-capture/mirroring cover without affecting background covers or screenshot locking. `ScreenPrivacyCover` uses a non-key `UIWindow` scoped to the active scene to cover both SwiftUI and UIKit presentations, and keeps its scene observers attached when `.fullScreen` / `.fullScreenCover` modals temporarily detach the root view (detaching only on scene disconnect or view dismantle).
- Brief scene deactivation caused by lock-screen biometric prompts or `AppIconCoordinator.applyAlternateIconName(_:)` system alerts does not raise the cover; actually entering the background immediately clears the flag, shows the cover, and locks. `.vaultDidLock` dismisses native photo previews.
- The Strongly Protected Library (`advancedDataProtectionEnabled`) previews media decrypted in memory without writing original plaintext temp files, keeping display and playback paths strictly separate from regular previews.
- The 0.3 s icon animation delay before manual unlock is a confirmed product decision; see [PRODUCT.md](../PRODUCT.md).

## Duo onboarding layout

Enabled only when `onHingeChange` reports hinge hardware: the continue button on passcode entry/confirmation screens pins to the bottom safe area whilst the input and errors scroll; layout switches between wide centred and compact by horizontal size class rather than hinge angle (per Apple's [Duo guidance](https://developer.apple.com/videos/play/tech-talks/111461/) and [DeviceHinge](https://developer.apple.com/documentation/swiftui/devicehinge)). Standard iPhone, iPad, and Mac Catalyst layouts remain unchanged.

## Verification focus

Run `test_app_lock.py` per [AGENTS.md](../AGENTS.md) and build affected platforms. Check automatic biometrics, manual passcode entry, cancelled auth, foreground/background transitions, and preview dismissal on lock; verify real biometrics, screenshots, and screen recording on physical hardware.
