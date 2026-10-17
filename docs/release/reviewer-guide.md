# Miradita reviewer guide — preparation draft

Apple TV is the first release target.
**The built-in Demo can be explored without an account. Final distribution-build identity and connected reviewer access remain unaccepted; this is not a submission-ready access note.**
The [release setup checklist](release-readiness.md#release-setup) separates internal TestFlight prerequisites, connected review access, live provider qualification and final submission facts.

## Explore without an account

The built-in demo needs no account, private network, VPN or Tailscale.
It is ordinary product functionality and uses clearly labeled synthetic data.

1. Open Miradita. Choose **Set up** if shown; otherwise use Menu/Back to enter Edit and open Settings with the gear button.
2. Choose **Try the demo**.
3. Browse **Computers**, **Work**, **Services** and **Library**. The healthy collection has 12 cards across six families; sample values are labeled **DEMO DATA**.
4. Open a computer to inspect its reported metrics and history. Use Back to return.
5. Open the service cards to inspect their details. Use Back after each.
6. Choose **Back to Settings**, then **Done** to close Settings and **Done** to return to View. Existing layout, source connections and saved sign-in should remain unchanged; do not reset or disconnect them.

Account-free normal Release simulator entry/return and the full signed-in physical Demo walkthrough passed separately before the latest top-padding correction. That correction passed its own physical restored-session/remote flow and capture; it did not rerun the full Demo. Their exact coverage, older intervals and retained driver failures are in the [verification register](release-readiness.md#verification-register). Verify the final distribution build and its labels before using these steps in submission notes. No credential reentry or data reset is requested.

## Native dashboard controls

View keeps the dashboard clear of refresh and disconnect controls.
Edit exposes arrangement and Settings; Settings holds connections, import and administrative actions.
Card, section, title and nested value edits inside Arrange remain drafts until the parent **Done**.
Use parent **Cancel** to discard those changes.
The dashboard title is separate from the device-local saved-layout name.
Use a disposable layout for editing or import acceptance; preserve any existing personal board.
Some provider-specific definitions remain under Advanced configuration.

## Connected review path — not ready yet

The synthetic API implementation has local checks, but its public routes remain disabled and a connected reviewer service is **not publicly deployed or accepted**.
No working endpoint or login is supplied by this draft.
Do not connect a personal server or ask reviewers to join a private network.

After an authorized service is provisioned and verified, dedicated review details belong only in App Store Connect review fields.
The connected walkthrough must separately cover Beszel sign-in/history/session restoration and Homepage source authorization/import.
It must verify correction, cancel/save, relaunch, forget and recovery on the final normal Release.
Direct Beszel success does not establish Homepage-to-Beszel integration or every upstream provider.
The built-in demo alone is not claimed to complete connected-feature review access.

## Scope and feedback

This candidate targets tvOS; other Apple platforms remain experimental and Android is unsupported.
iCloud synchronization is a future enhancement, not part of this release.
Homepage, Beszel and the healthy demo are enabled; experimental Homarr import and developer scenarios are disabled.
Final support/privacy destinations and review contact remain unverified.
Feedback should identify the build, screen and observed behavior; never include passwords, tokens or private configuration.
