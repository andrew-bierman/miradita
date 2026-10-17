# Miradita reviewer guide — preparation draft

Apple TV is the first release target. These instructions are prepared for the final normal Release.
**Final-build walkthrough and reviewer access remain unaccepted; this is not a submission-ready access note.**
See the [release register](release-readiness.md) for current results and gates.

## Explore without an account

The built-in demo needs no account, private network, VPN or Tailscale.
It is ordinary product functionality and uses clearly labeled synthetic data.

1. Open Miradita. Choose **Set up** if shown; otherwise use Menu/Back to enter Edit and open Settings with the gear button.
2. Choose **Try the demo**.
3. Browse **Computers**, **Work**, **Services** and **Library**. The healthy collection has 12 cards across six families; sample values are labeled **DEMO DATA**.
4. Open a computer to inspect its reported metrics and history. Use Back to return.
5. Open the service cards to inspect their details. Use Back after each.
6. Choose **Back to Settings**, then **Done** to close Settings and **Done** to return to View. Existing layout, source connections and saved sign-in should remain unchanged; do not reset or disconnect them.

The ordinary Settings-to-demo preservation journey passed on the disposable simulator, including all 12 cards and two computers’ 15 metric groups. A focused follow-up passed with the corrected gear, title containment and Back label.
Check the exact normal Release build before copying these steps into review notes.
The reviewed synthetic gallery does not establish normal Release or physical acceptance.
A normal Release build is installed on the paired physical Apple TV, but its walkthrough remains blocked: UIKit reports a foreground-inactive scene and current live-host/navigation acceptance has not passed. Resolve normal hardware activation and verify the release register before treating this as a completed reviewer walkthrough. No credential reentry or data reset is requested.

## Native dashboard controls

View keeps the dashboard clear of refresh and disconnect controls.
Edit exposes arrangement and Settings; Settings holds connections, import and administrative actions.
Card, section, title and nested value edits inside Arrange remain drafts until the parent **Done**.
Use parent **Cancel** to discard those changes.
The dashboard title is separate from the device-local saved-layout name.
Use a disposable layout for editing or import acceptance; preserve any existing personal board.
Some provider-specific definitions remain under Advanced configuration.

## Connected review path — not ready yet

A dedicated ordinary-internet HTTPS service is being prepared with synthetic accounts and API data.
Its implementation has local checks, but it is **not publicly deployed or accepted**.
No working endpoint or login is supplied by this draft.
Do not connect a personal server or ask reviewers to join a private network.

Once provisioned and verified, dedicated review details will be supplied only through App Store Connect review fields.
The connected walkthrough must separately cover Beszel sign-in/history/session restoration and Homepage source authorization/import.
It must verify correction, cancel/save, relaunch, forget and recovery on the final normal Release.
Direct Beszel success does not establish Homepage-to-Beszel integration or every upstream provider.
The built-in demo alone is not claimed to complete connected-feature review access.

## Scope and feedback

This candidate targets tvOS; other Apple platforms remain experimental and Android is unsupported.
iCloud synchronization is a future enhancement, not part of this release.
Homepage, Beszel and the healthy demo are enabled; experimental Homarr import and developer scenarios are disabled.
Final support/privacy destinations and review contact are still being verified.
Feedback should identify the build, screen and observed behavior; never include passwords, tokens or private configuration.
