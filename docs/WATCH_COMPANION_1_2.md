# AnesPayTracker 1.2 — Apple Watch development

**Development only. Do not archive, distribute, submit, merge into main, or replace 1.1 (12) until Jason explicitly approves.** The existing production app and TestFlight build remain in place. Start from main at fefa3a3.

## Isolation

- Branch: `feature/watch-companion-1.2`.
- All experimental bundle identifiers use `com.anespay.tracker.watchlab` (including Watch and Live Activity targets). Display name AnesPay Lab; URL scheme anespaylab. Both configurations use marketing version 1.2.
- Standard release app ID remains unchanged on main. Lab has a separate app container. No production data imported into the lab. No iCloud or server sync.
- Build and test unsigned on simulators. A separate Apple Watch scheme builds the companion. GitHub Actions only tests/builds unsigned; no upload.
- Restoring original production app IDs, URL scheme, display name, signing and actual release build number is a deliberate review step before any future merge or release. Check Xcode Cloud branch triggers before distribution and revisit branch-specific verifiers.

## First working slice

The watch lists eligible case-time sites, shows case number, elapsed time, today's completed cases and minutes. Start/Stop sends a timestamped request to the paired iPhone using WatchConnectivity. The iPhone runs the existing CaseTracker with its SwiftData context. The watch only confirms after receiving the saved state; success or failure gives haptic feedback. A start UUID becomes the saved case UUID to reject replay. Stop targets the exact running case. Case numbers/time only, no patient details. The phone updates its existing reminder and Live Activity scheduling. Stale commands, overlaps, already-running cases, unavailable sites, uncommitted phone edits and uncertain delivery are rejected or surfaced. The user refreshes before any retry.

This first slice intentionally **requires the paired phone to be reachable**. Disconnection disables recording and displays a warning. No offline queued action is presented as saved. The production database model is unchanged.

## Next development and release gate

- Implement a persistent ordered outbox on watchOS that captures both start and stop while disconnected. Persist timestamps and IDs before acknowledging locally; show Pending versus Saved. Reconcile conflicts explicitly, support duplicates and restart recovery, and test a disconnected start/stop pair, out-of-order and duplicate delivery, iPhone edits, device clocks, midnight and multiple sites. No automatic overlapping shifts or historical invoice changes.
- Decide how reminders are delivered during disconnected capture; avoid duplicate notifications across devices. Validate 15-minute reminders and haptics on a physical Watch, including Focus and phone locked/backgrounded. Validate no accidental start or stop.
- Add complication and Smart Stack access only after the core flow is reliable.
- Run paired simulator and device QA: start watch/stop phone, start phone/stop watch, launch recovery, connection loss and unknown acknowledgment, site selection, rate snapshots, today's actual minutes and invoice/pay results. Check accessibility, large text, battery, dark appearance, and data-store safety. Verify existing app and historical data on a backup-protected test device only when authorized.
- Do not distribute 1.2 or disturb 1.1 (12) until explicitly approved.
