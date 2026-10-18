# Miradita reviewer guide

Apple TV is the first release target.
The current uploaded candidate is tvOS **1.0.0 (1)**, native source `7386924ac7f481c17d41894b3ec93107641ac3a6`. Apple validation, upload and processing are complete. App Review submission has not occurred.

## Current status — October 17, 2026

- The public synthetic service is deployed at https://miradita-reviewer-sandbox.abbierman101.workers.dev. Its public HTTPS harness passed 22 checks. Public [support](https://miradita-reviewer-sandbox.abbierman101.workers.dev/support), [privacy](https://miradita-reviewer-sandbox.abbierman101.workers.dev/privacy) and [setup guidance](https://miradita-reviewer-sandbox.abbierman101.workers.dev/reviewer) are available.
- The normal signed Release public Beszel simulator journey passed one case in **253.697 seconds**, zero failures or skips: wrong/correct credentials, two hosts and history, Memory detail, remembered terminate/relaunch, disconnect/forget and relaunch.
- The ordinary signed Release account-free Demo simulator journey passed in **104.917 seconds**, zero failures or skips, after a five-second passive settle. The earlier return-flow failure remains a timing concern.
- The public Homepage normal signed Release simulator journey passed one case in **927.560 seconds** of XCTest time (**993.44 seconds** total MCP time), zero failures or skips. Full setup, independent source authorization/import and credential lifecycle passed. This synthetic result does not establish complete provider compatibility.
- English (U.S.) listing fields, URLs, contact, manual release timing and build selection are saved. Free pricing at 0.00 across 175 regions, with availability after manual release, is saved. Privacy text and No Data Collected responses are published after Andrew’s approval; Apple displayed Published by Andrew Bierman. Chrome file-URL access currently blocks screenshot and source-JSON attachment uploads. Apple’s Add for Review check reports that at least one screenshot is required; the browser security policy prevents the agent from opening Chrome’s internal settings, so that file-access switch needs manual enablement. App Store review has not been submitted.
- External Beta App Review is submitted and **Waiting for Review**, with **Remove from Review** available. **Miradita Beta** (external) has one tester and one build; build 1 has two attached groups including the internal group with one tester. The external tester still shows **No Builds Available** while Apple review is pending. No invitation delivery, installation or tester execution is established.

These current native results are normal Release **simulator** evidence. Historical physical results below and in the [verification register](release-readiness.md#verification-register) belong to their named earlier binaries. No current physical-device or TestFlight execution is claimed. The [release setup checklist](release-readiness.md#release-setup) tracks the remaining acceptance and submission steps.

## Explore without an account

The built-in demo needs no account, private network, VPN or Tailscale.
It is ordinary product functionality and uses clearly labeled synthetic data.

1. Open Miradita. Choose **Set up** if shown; otherwise use Menu/Back to enter Edit and open Settings with the gear button.
2. Choose **Try the demo**.
3. Browse **Computers**, **Work**, **Services** and **Library**. The healthy collection has 12 cards across six families; sample values are labeled **DEMO DATA**.
4. Open a computer to inspect its reported metrics and history. Use Back to return.
5. Open the service cards to inspect their details. Use Back after each.
6. Choose **Back to Settings**, then **Done** to close Settings and **Done** to return to View. Existing layout, source connections and saved sign-in should remain unchanged; do not reset or disconnect them.

The current normal signed Release simulator result qualifies this ordinary account-free route after the passive settle. Earlier account-free simulator and full signed-in physical Demo walkthroughs retain their own source/binary boundaries in the [verification register](release-readiness.md#verification-register). Allow transitions to finish before the next action. No existing personal session or data should be reset to explore Demo.

## Native dashboard controls

View keeps the dashboard clear of refresh and disconnect controls.
Edit exposes arrangement and Settings; Settings holds connections, import and administrative actions.
Card, section, title and nested value edits inside Arrange remain drafts until the parent **Done**.
Use parent **Cancel** to discard those changes.
The dashboard title is separate from the device-local saved-layout name.
Use a disposable layout for editing or import acceptance; preserve any existing personal board.
Some provider-specific definitions remain under Advanced configuration.

## Public Beszel review path

The isolated synthetic Worker is deployed from infrastructure source `5be4351`, version `96f81eda-2832-4d55-8c35-3589e77b1490`. It provides two invented hosts, 60 history samples per host and three Homepage proxies. The 22 HTTPS checks used an explicitly identified client User-Agent; the default Python User-Agent received Cloudflare error 1010. HTTP results and the separately passed native Beszel journey have distinct scopes.

Dedicated credentials belong only in Apple's private review fields. Do not use a personal server or require a private network.

1. Press Menu/Back to enter Edit, select the Settings gear and choose **Beszel sign-in**.
2. Enter `https://miradita-reviewer-sandbox.abbierman101.workers.dev` in **Beszel server URL**, without an API path.
3. Enter the dedicated email and password supplied privately. Leave **Remember on this device** enabled to retain the session, then choose **Connect**.
4. Close Settings with **Done**. While in Edit, open **DEMO Server** or **DEMO Workstation** to inspect its metrics and history, including Memory detail. Use Back to return.
5. Choose the dashboard's **Done** for quiet View mode. Press Menu/Back to enter Edit again when you want to inspect a card.
6. **Disconnect and forget** in Settings removes the saved Beszel connection locally. It does not revoke a server-issued token.

## Public Homepage review path

Homepage source authorization is separate from Beszel sign-in. The public [setup guide](https://miradita-reviewer-sandbox.abbierman101.workers.dev/reviewer) and [private note template](store-listing.md#private-app-review-notes--template) describe Advanced source JSON, separate origin-scoped HTTP Basic credentials and preview/import. Supply credential-free source definitions privately; never put credentials in JSON.

The current source `7386924` normal signed Release simulator test `testBasicSetupImportRememberAndForget` passed in 927.560s of XCTest time, zero failures/skips, using compact single-line source JSON. It covered setup save/relaunch; anonymous, wrong and correct Basic authorization; Cancel; Remember off/on and relaunch; preview/import of three cards; queue field selection persistence; Forget/relaunch; explicit bearer preview; and final Forget with anonymous state and zero saved credential references.

The initial pretty-printed JSON entry attempt failed its exact-text-entry assertion in 156.484s before **Save sources**. It remains a retained input-driver failure; no production root cause is established. Use the compact single-line source JSON supplied privately. A layout configuration URL does not install source definitions or credentials. Synthetic acceptance does not establish universal Homepage parity or the independent live Homepage-to-Beszel route.

The revised public guidance received review with zero findings and passed three static cases. Its wording-only deployment is live; all 22 HTTPS checks passed again, with API source/config and deployed secrets retained. The native journeys exercised the same API implementation before this HTML-only update. The private source-JSON attachment is still blocked by Chrome file-URL access.

## Scope and feedback

This candidate targets tvOS; other Apple platforms remain experimental and Android is unsupported.
iCloud synchronization is a future enhancement, not part of this release.
Homepage, Beszel and the healthy demo are enabled; experimental Homarr import and developer scenarios are disabled.
Public support and privacy use admin@biermancollective.com; mailbox delivery has not been independently verified. Keep private App Review contact details in Apple's private fields.
Feedback should identify the build, screen and observed behavior; never include passwords, tokens or private configuration.
