# Miradita reviewer guide — preparation draft

Apple TV is the first release target. These instructions are prepared for the final normal Release.
**Engineering Release walkthroughs passed as scoped below. Final distribution-build identity and connected reviewer access remain unaccepted; this is not a submission-ready access note.**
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
The earlier Debug screenshot gallery does not establish normal Release or physical acceptance; the newer Release screenshots are separately scoped below.
The earlier, pre-padding normal Release baseline passed saved-session restoration, two real hosts with history, navigation/focus, Settings refresh, Home/reentry and terminate/relaunch restoration in 132.491 seconds. Its physical soak also passed in 905.726 seconds, with 904 seconds of observation, updating samples and no measured frame shift.
Automatic screen saver and sleep were disabled for these passes. Earlier startup and accessibility-hierarchy failures remain historical evidence with no proven authentication, Keychain or screen-saver cause.
The disposable saved-layout-copy flow passed in 227.993 seconds with no failures or skips on the same installed app: the copy stayed selected after relaunch, the original active layout and initial saved-layout ID set were restored, only the validated copy was deleted, and the flow ended in clean View. This does not establish complete serialized layout/source equality or editing every field; the original session and source configuration were unedited.
The clean account-free normal Release simulator walkthrough passed in 83.910 seconds, with no failures or skips: ordinary entry, one host and one operational Demo detail, Back to Settings and return to the dashboard. The simulator was newly created for this task; no app arguments, environment, configuration or credentials were injected. Settings showed Not connected with no Disconnect control before and after Demo. All seven settled original screenshots were reviewed individually by the native owner, caller and independent visual reviewer; the Demo entry capture shows the focused first-host viewport, rather than the whole board. This proves account-free entry and return on that simulator, not full connected-feature or physical acceptance.

The [mixed-row spacing correction](https://github.com/andrew-bierman/miradita/issues/11#issuecomment-6234970734) passed its simulator regression and rendered review. The updated normal Release live flow passed physically in 131.418 seconds. The full physical Demo walkthrough passed in 218.531 seconds, with no failures or skips, on that unchanged updated app: all 12 details across six families, both 30-sample host histories, Demo provenance, Back-to-Settings focus, original active layout and saved-layout ID set, original host IDs and final clean View. This checks identity and navigation, not complete serialized configuration equality or every plotted point.

The earlier physical driver failures at Workers (390.380 seconds) and Network after eight details (232.448 seconds) remain recorded; both teardowns restored the original live View. A normal Release simulator diagnostic failed in 108.219 seconds and showed a column-navigation cycle. The corrected driver aligned columns before vertical movement and passed all 12 simulator routes in 109.628 seconds before the physical retry. Actual remote focus and all content, preservation and cleanup assertions remained required. No production focus or authentication defect was established by those failures. No credential reentry or data reset is requested.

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
