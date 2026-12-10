# Miradita — prepared tvOS store copy

Prepared October 17 and updated October 18, 2026 for English (U.S.), tvOS 1.0.0 (1), native source `7386924ac7f481c17d41894b3ec93107641ac3a6`. App Store review is **Waiting for Review**, with one submitted item for tvOS 1.0.0 build 1. Apple displayed October 18, 2026 at 12:30 AM. [Submission `5adbe4d4-ea7d-4881-87f0-b2d1a6f26d14`](https://appstoreconnect.apple.com/apps/6824043944/distribution/reviewsubmissions/details/5adbe4d4-ea7d-4881-87f0-b2d1a6f26d14) is persisted; approval and public availability are not claimed.

## Current saved state

English (U.S.) listing copy, URLs, version, contact and visible build selection **1.0.0 (1)** are saved in App Store Connect. Subtitle, Utilities category, content rights and age rating **4+** are saved. Free pricing at **0.00** in **175 regions**, with availability after manual release, is saved. Manual release was confirmed checked before submission. The privacy URL, Apple TV privacy text and **No Data Collected** responses are published after Andrew’s approval; Apple displayed Published by Andrew Bierman. After Andrew enabled Chrome file access, two native **3840×2160** screenshots and **Miradita-reviewer-setup.zip** were uploaded and persisted after reload. Private contact/credentials and 2,108-character review notes explicitly referencing the ZIP are saved.

The public Beszel and Homepage normal signed Release simulator tests have passed. At its last readback, external Beta App Review was submitted and **Waiting for Review**, with **Remove from Review** available. **Miradita Beta** (external) had one tester and one build; build 1 had two attached groups including the internal group with one tester. The external tester showed **No Builds Available** pending Apple review. No invitation delivery, installation or TestFlight execution is claimed.

The [App Review submission plan](../plans/2026-10-17-2123-feat-app-review-submission-plan.md) governs this submission. The private reviewer template below retains blank credentials even though the actual values are saved privately in App Store Connect. The attached archive contains credential-free setup instructions and compact source JSON. This submission does not complete broader engineering qualification.

## English (U.S.) listing fields

### Name

```text
Miradita
```

### Subtitle

```text
Your dashboard, at a glance
```

### Primary category

Utilities

### Keywords

```text
dashboard,monitoring,homelab,server,beszel,homepage,metrics,status,charts,selfhosted
```

### Promotional text

```text
Give your computers, services and metrics a place on the big screen. Make a dashboard your own, or explore the built-in demo.
```

### Description

```text
Bring your monitoring dashboard to Apple TV.

Miradita puts your computers, services and metrics on the big screen. Connect to Beszel for computer statistics and history, or bring in supported cards from your Homepage dashboard.

MAKE IT YOURS
Arrange and resize cards, organize sections, and choose the values and labels that matter to you. Save separate layouts for different views. Adjust appearance, density, columns and paging in Settings.

TAKE A CLOSER LOOK
Open cards to explore their details and available history. Keep the dashboard clear in View mode, then enter Edit when you want to change the layout or manage connections.

EXPLORE BEFORE CONNECTING
Try the built-in offline demo without an account or server. Its computers, services and other sample cards use clearly labeled invented data.

CONNECT YOUR OWN SOURCES
Your Apple TV needs access to a compatible Beszel or Homepage server to display your own data. Homepage support depends on the widget and available fields; preview the import and its coverage before applying it. Source definitions and some advanced options require configuration JSON. Beszel sign-in and Homepage source authorization are separate.

Layouts and remembered connections are stored on your device. Use HTTPS for your server connections.
```

### Copyright

```text
2026 Bierman Collective LLC
```

### Public destinations and contact

| Field | Listing value |
| --- | --- |
| Marketing URL | https://miradita-reviewer-sandbox.abbierman101.workers.dev/ |
| Support URL | https://miradita-reviewer-sandbox.abbierman101.workers.dev/support |
| Privacy Policy URL | https://miradita-reviewer-sandbox.abbierman101.workers.dev/privacy |
| Reviewer setup guide | https://miradita-reviewer-sandbox.abbierman101.workers.dev/reviewer |
| Public support, privacy and beta feedback email | admin@biermancollective.com |

These are the deployed Miradita pages. The company email is designated for this release; mailbox delivery has not been independently verified. The reviewer setup guide is supplemental guidance, not a replacement for private credentials or connected native acceptance.

## Apple TV Privacy Policy text — published

The Apple TV privacy text, policy URL and privacy responses were published after Andrew’s action-time approval. Apple displayed Published by Andrew Bierman. The deployed policy remains aligned with the verified service settings.

```text
Miradita displays information from servers you configure. Layouts, source definitions, preferences and saved import snapshots are stored locally on your Apple TV. Remembered session tokens and source credentials use the device’s non-syncing Keychain. Credentials and data requests go to the servers you authorize; those servers receive network and authentication information under their operators’ privacy practices. Use HTTPS.

The built-in offline demo uses invented data and requires no account. Miradita includes no advertising or third-party analytics SDK and does not track you across apps or websites.

Our public website and synthetic reviewer service run on Cloudflare. Application request logs and tracing are disabled, and our Worker does not log requests, passwords or tokens. Cloudflare still processes requests and may process operational and security telemetry, including IP addresses, under its own practices. The public pages have no analytics scripts, contact forms or application-set cookies.

If you email support, we receive your address and the information you send to help answer your request. Do not send credentials or private server content. Use Forget in the relevant connection settings to remove remembered credentials locally; server-side access must be managed on that server.

Privacy questions and support: admin@biermancollective.com
Full policy: https://miradita-reviewer-sandbox.abbierman101.workers.dev/privacy
```

## Private App Review notes — TEMPLATE

**Source template only.** Public Beszel and Homepage tests have passed on the current normal signed Release simulator. Actual review credentials and contact details are saved privately in App Store Connect; all credential values below remain blank. The saved 2,108-character notes reference the attached **Miradita-reviewer-setup.zip**. Never commit completed credentials, private contact details or authenticated attachments to this file. The public service address below is intentionally public.

### Dedicated access fields — leave blank in source

- Beszel email:
- Beszel password:
- Homepage HTTP Basic username:
- Homepage HTTP Basic password:

### Notes to paste after verification

Miradita is a configurable monitoring dashboard for Apple TV. Start with the built-in offline demo, then connect to the dedicated public synthetic Beszel service. No Miradita account, VPN or private network is required for these review paths. All review hosts, metrics and queue entries are invented.

**1. Explore the offline demo**

1. Open Miradita. Choose **Set up** if shown. Otherwise press Menu/Back to enter Edit and select the Settings gear.
2. Choose **Try the demo**. Browse **Computers**, **Work**, **Services** and **Library**. Sample information is labeled **DEMO DATA**.
3. Open a computer to view its metrics and history. Use Back to return, then try another card's details.
4. Choose **Back to Settings**, then **Done** to close Settings and **Done** to return to View. Allow the screen to finish transitioning before the next action.

**2. Connect to the public Beszel service**

1. Press Menu/Back to enter Edit, select the Settings gear, then choose **Beszel sign-in**.
2. In **Beszel server URL**, enter `https://miradita-reviewer-sandbox.abbierman101.workers.dev` without an API path.
3. Enter the dedicated Beszel email and password from the private access fields. Leave **Remember on this device** enabled to retain the session locally, then choose **Connect**.
4. Close Settings with **Done**. While in Edit, open **DEMO Server** or **DEMO Workstation** to inspect computer metrics and recent history. Use Back to return. Choose the dashboard’s **Done** button for quiet View mode; press Menu/Back to enter Edit again when you want to inspect a card.
5. Connection management is in Settings. **Disconnect and forget** removes this device's saved Beszel sign-in; it does not revoke a server-issued token.

**3. Supplemental Homepage source import**

Homepage authorization is separate from Beszel sign-in. Extract **Miradita-reviewer-setup.zip** from the private review attachment. It contains **README.txt** and compact single-line **reviewer-source.json**, with no credentials. Read the README and use the complete JSON file contents in the following steps; use the separate private access fields for authentication.

1. Open Settings → **Import & configuration**. On **Dashboard setup**, choose **Configure sources** → **Advanced: source JSON**.
2. Paste the complete, compact, single-line source JSON into **Source JSON**, then choose **Save sources**. It defines the board endpoint and three synthetic sources at the public service origin.
3. In **Configure sources**, open **Source credentials**, select the public service origin and choose **HTTP Basic**. Enter the separate Homepage username and password from the private access fields.
4. Assign the connection to **Homepage board**, **DEMO systems**, **DEMO server** and **DEMO queue**. Enable **Remember on this device** if desired, then choose **Save connection**.
5. Return to **Dashboard setup** and choose **Preview current Homepage**. Inspect the cards and **Inspect import coverage** before applying the import. Use a disposable saved layout. Choose **Review import choices**, select the desired cards and finish the import. **Use dashboard** belongs to layout previews, rather than this Homepage source-import path.

The **HTTPS configuration URL** field imports a dashboard layout; it does not install source definitions or credentials. The protected `/synthetic/deployment` endpoint provides the source document for preparation and is not an app onboarding URL.

For access help, email admin@biermancollective.com without including passwords or session tokens. If an API request is rate limited, wait a minute before retrying.

## Evidence boundaries and final entry checks

- The dedicated Worker is deployed at the public origin above, version `96f81eda-2832-4d55-8c35-3589e77b1490`, from infrastructure source `5be4351`. The reported public HTTPS harness passed 22 checks using an explicitly identified client User-Agent: two hosts, 60 history samples each and three Homepage proxies. The default Python User-Agent received Cloudflare error 1010. These are HTTP results, not native connected acceptance.
- The public Beszel normal signed Release simulator journey at native source `7386924` passed one case in 253.697 seconds, zero failures or skips. It covered wrong/correct credentials, two hosts and history, Memory detail, remembered terminate/relaunch, disconnect/forget and relaunch.
- The public Homepage normal signed Release simulator test `testBasicSetupImportRememberAndForget` at native source `7386924` passed one case, zero failures/skips: 927.560s XCTest time, 993.44s total MCP time. Compact single-line JSON setup/save/relaunch, anonymous/wrong/correct Basic, Cancel, Remember off/on/relaunch, preview/import of three cards, queue field selection persistence, Forget/relaunch, explicit bearer preview and final Forget/anonymous state with zero saved credential references passed. The initial pretty-JSON exact-text-entry failure at 156.484s occurred before Save and remains retained; no production root cause is established.
- The ordinary signed Release account-free Demo flow passed one simulator case in 104.917 seconds with zero failures or skips after a five-second passive settle. Retain the earlier return-flow failure as a timing concern; neither current simulator result establishes physical-device or TestFlight execution.
- The uploaded candidate remains 1.0.0 (1), source `7386924ac7f481c17d41894b3ec93107641ac3a6`. The capture harness comparison found all 133 production files byte-identical. Infrastructure and listing work do not establish a new native build.
- Revised public guide copy received zero review findings and passed three static cases. Its wording-only deployment is live from `5be4351`, version `96f81eda-2832-4d55-8c35-3589e77b1490`; all 22 public HTTPS checks passed again. API source/config and deployed secrets were retained. Native acceptance above exercised the same API implementation before this HTML-only update.
- Two native 3840×2160 screenshots and the credential-free **Miradita-reviewer-setup.zip** persisted after reload. Direct JSON attachment was unsupported; the ZIP contains **README.txt** and single-line **reviewer-source.json**. Archive SHA256: `cc1514f17d382daeeb8286e5d04149fb6be0648c6de5ea22b83930f37f613ce1`. Private review credentials/contact and 2,108-character notes referencing the archive are saved.
- Listing/privacy publication, manual release selection and final submission checks are complete for this submitted item. App Store Connect persisted **Waiting for Review**, one submitted tvOS 1.0.0 build 1 item, submission `5adbe4d4-ea7d-4881-87f0-b2d1a6f26d14`, with Apple's displayed date October 18, 2026 at 12:30 AM. External Beta App Review remains separately Waiting for Review at its last readback. Neither queue status establishes approval, delivery, installation or public release.

Copy intentionally limits Homepage support to supported cards and fields. It makes no claim of complete provider parity, additional platform availability, live experimental integrations, synchronization, broad accessibility qualification or all-day acceptance. No native tests, builds, browser operations or deployments were performed to author this document.
