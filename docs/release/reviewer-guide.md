# Miradita reviewer guide

Apple TV is the first release target.
The current candidate is tvOS **1.0.0 (1)**, native source `7386924ac7f481c17d41894b3ec93107641ac3a6`. Its App Store submission is **Waiting for Review**, with one submitted item. Apple displayed October 18, 2026 at 12:30 AM. [View the persisted submission](https://appstoreconnect.apple.com/apps/6824043944/distribution/reviewsubmissions/details/5adbe4d4-ea7d-4881-87f0-b2d1a6f26d14).

## Current status — October 18, 2026

- The public synthetic service is deployed at https://miradita-reviewer-sandbox.abbierman101.workers.dev. Its public HTTPS harness passed 22 checks. Canonical [support](https://github.com/andrew-bierman/miradita/issues), [privacy](https://biermancollective.com/privacy-policy) and [setup guidance](https://miradita-reviewer-sandbox.abbierman101.workers.dev/reviewer) are available.
- The normal signed Release public Beszel simulator journey passed one case in **253.697 seconds**, zero failures or skips: wrong/correct credentials, two hosts and history, Memory detail, remembered terminate/relaunch, disconnect/forget and relaunch.
- The ordinary signed Release account-free Demo simulator journey passed in **104.917 seconds**, zero failures or skips, after a five-second passive settle. The earlier return-flow failure remains a timing concern.
- The public Homepage normal signed Release simulator journey passed one case in **927.560 seconds** of XCTest time (**993.44 seconds** total MCP time), zero failures or skips. Full setup, independent source authorization/import and credential lifecycle passed. This synthetic result does not establish complete provider compatibility.
- English (U.S.) listing fields, URLs, contact and build selection are saved. Free pricing at 0.00 across 175 regions and manual release timing are saved; manual release was confirmed before submission. Privacy text and No Data Collected responses are published after Andrew’s approval. After Andrew enabled Chrome file access, two native 3840×2160 screenshots and the credential-free reviewer ZIP were uploaded and persisted after reload. Private review contact/credentials and 2,108-character notes referencing the ZIP are saved.
- At its last readback, external Beta App Review was submitted and **Waiting for Review**, with **Remove from Review** available. **Miradita Beta** (external) had one tester and one build; build 1 had two attached groups including the internal group with one tester. The external tester showed **No Builds Available** while Apple review was pending. No invitation delivery, installation or tester execution is established.

These current native results are normal Release **simulator** evidence. Historical physical results below and in the [verification register](release-readiness.md#verification-register) belong to their named earlier binaries. Release qualification uses automated simulator/XCUITest/E2E tests (or shipping blind); manual physical Apple TV QA is not a release gate. The [release setup checklist](release-readiness.md#release-setup) tracks the remaining submission steps.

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

Homepage source authorization is separate from Beszel sign-in. The public [setup guide](https://miradita-reviewer-sandbox.abbierman101.workers.dev/reviewer) and [private note template](store-listing.md#private-app-review-notes--template) describe Advanced source JSON, separate origin-scoped HTTP Basic credentials and preview/import. The private review attachment **Miradita-reviewer-setup.zip** contains **README.txt** and compact single-line **reviewer-source.json**. Extract the archive and paste the complete JSON file's contents into Source JSON; credentials are supplied separately in Apple's private fields and are absent from the archive.

The current source `7386924` normal signed Release simulator test `testBasicSetupImportRememberAndForget` passed in 927.560s of XCTest time, zero failures/skips, using compact single-line source JSON. It covered setup save/relaunch; anonymous, wrong and correct Basic authorization; Cancel; Remember off/on and relaunch; preview/import of three cards; queue field selection persistence; Forget/relaunch; explicit bearer preview; and final Forget with anonymous state and zero saved credential references.

The initial pretty-printed JSON entry attempt failed its exact-text-entry assertion in 156.484s before **Save sources**. It remains a retained input-driver failure; no production root cause is established. Use the compact single-line source JSON supplied privately. A layout configuration URL does not install source definitions or credentials. Synthetic acceptance does not establish universal Homepage parity or the independent live Homepage-to-Beszel route.

The revised public guidance received review with zero findings and passed three static cases. Its wording-only deployment is live; all 22 HTTPS checks passed again, with API source/config and deployed secrets retained. The native journeys exercised the same API implementation before this HTML-only update. Apple did not accept a direct JSON attachment, so the source document and README were supplied in the ZIP instead. Archive SHA256: `cc1514f17d382daeeb8286e5d04149fb6be0648c6de5ea22b83930f37f613ce1`.

App Store review and external Beta App Review are separate queues. Waiting for Review establishes submission, not approval or public availability. Broader engineering, provider and physical-device qualifications retain their recorded limits.

## Scope and feedback

This candidate targets tvOS; other Apple platforms remain experimental and Android is unsupported.
Layouts and source definitions sync through the user's own iCloud key-value storage. Sync is on by default and can be turned off under Settings → Version History & Sync. Passwords and tokens are not part of it.
Homepage, Beszel and the healthy demo are enabled; experimental Homarr import and developer scenarios are disabled.
Public support uses https://github.com/andrew-bierman/miradita/issues and privacy policy is at https://biermancollective.com/privacy-policy (Data Not Collected; privacy sign-off cleared). Keep private App Review contact details in Apple's private fields.
Feedback should identify the build, screen and observed behavior; never include passwords, tokens or private configuration.
