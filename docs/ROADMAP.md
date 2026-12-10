# Miradita tvOS roadmap

Internal TestFlight is the first distribution milestone. Andrew still needs to confirm which signed build to qualify, the live Apple account state, and the date and applicability of the earlier 8:00 a.m. Mountain Time release target. Andrew owns the public release decision. [Release checklist](RELEASING.md) · [Release ledger](https://github.com/andrew-bierman/miradita/issues/19)

## Shipped and verified

- The 2026-12-10 UTC inventory checked `main` at `e8330ad67eaf16ed92d4df8d85e59b60c01c08e3`. PR #25 landed the tvOS and mobile export compliance declarations at `629b3bb1a485c086cf0fff39491207a19db7373a`, and PR #23 merged the tvOS integration at the checked revision. PR #26 had already landed the Mac-only declaration. [PR #25](https://github.com/andrew-bierman/miradita/pull/25) · [PR #23](https://github.com/andrew-bierman/miradita/pull/23) · [PR #26](https://github.com/andrew-bierman/miradita/pull/26)
- Native checks failed before running any steps for both the final PR #23 head (`b3ba0239ab96951446d03fe1383d532be07a2f50`) and the integrated `main` revision. GitHub's annotation cited a recent payment failure or insufficient spending limit, with the specific cause pending account-owner confirmation. The inventory found no later green run for the integrated SHA. The Dec 5 green run at `8b590244` and the Dec 7 green run at `8db794f` cover their own revisions. [PR #23 Native job](https://github.com/andrew-bierman/miradita/actions/runs/48473700912/job/148903985684) · [Main Native job](https://github.com/andrew-bierman/miradita/actions/runs/48473713427/job/148904025652) · [Dec 5 run](https://github.com/andrew-bierman/miradita/actions/runs/47554003547) · [Dec 7 run](https://github.com/andrew-bierman/miradita/actions/runs/47907150992)
- The uploaded tvOS **1.0.0 (1)** came from native source `7386924ac7f481c17d41894b3ec93107641ac3a6`. Its receipts cover hosted package and unsigned tvOS checks, Xcode Cloud smoke, and three signed simulator journeys. The integrated source declares Boolean `ITSAppUsesNonExemptEncryption=false` for tvOS. The authorized Apple operator needs to compare the selected signed archive and its Apple record before qualification. [Candidate CI](https://github.com/andrew-bierman/miradita/actions/runs/39079092282) · [Source comparison](https://github.com/andrew-bierman/miradita/compare/7386924ac7f481c17d41894b3ec93107641ac3a6...e8330ad67eaf16ed92d4df8d85e59b60c01c08e3) · [Verification register](release/release-readiness.md#verification-register)
- The Oct 18, 2026 at 07:22 UTC App Store Connect receipt recorded build 1 processed and **Ready to Test** for the internal group, with Andrew marked **Invited**. External Beta App Review showed **Waiting for Review**, and the external tester showed **No Builds Available**. The App Store submission separately showed **Waiting for Review** with **Manual Release**. Live readback and physical TestFlight installation remain open. [Apple checkpoint](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531)
- The sanitized engineering baseline includes native renderer fixtures, typed Homepage retention and last-good responses, and self-hosted session restoration. The Oct 17 physical run at engineering Release `c86420d` covered three refreshes with no measured vertical shift over 35 seconds and a restored session. Physical acceptance of the eventual TestFlight selection still needs idle, recovery and soak evidence. [Private baseline](https://github.com/andrew-bierman/miradita/issues/15) · [Homepage retention plan](plans/homepage-data-retention.md) · [Physical refresh receipt](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6227944465)

## Launch blockers in order

<a name="native-ci-qualification"></a>

### 1. Restore green Native checks

The native integrator owns verification. Andrew or the authorized GitHub billing administrator confirms and resolves the pre-start payment or spending-limit condition. The rig operator reconciles existing task `mira-ui9or`, which had exhausted dispatch attempts at the Dec 10 inventory and already owns engineering qualification and the source comparison.

Record a green Native job on the integrated SHA with package coverage, the named synthetic Swift HTTP test, source export compliance preflight, unsigned tvOS Release build and the built plist assertion. Record billing recovery in sanitized form. If a repository fix is needed, capture scoped proof and the reviewed merge. [Failed Native job](https://github.com/andrew-bierman/miradita/actions/runs/48473713427/job/148904025652) · [CI definition at the checked SHA](https://github.com/andrew-bierman/miradita/blob/e8330ad67eaf16ed92d4df8d85e59b60c01c08e3/.github/workflows/ci.yml) · [Release ledger](https://github.com/andrew-bierman/miradita/issues/19)

<a name="internal-testflight-install"></a>

### 2. Confirm internal TestFlight delivery and installation

Andrew selects the signed build after reviewing the source and archive comparison, with current engineering proof for a successor build. The authorized Apple operator checks processing, expiry, group assignment and actual invitation delivery and acceptance. The device operator installs and launches the selected build from TestFlight and records the date, device, tvOS version and installed version/build. Coordinate this receipt with `mira-t35gk`, which already includes internal installation. [Packaging and access](https://github.com/andrew-bierman/miradita/issues/13) · [Operator checklist](RELEASING.md#operator-checklist)

<a name="physical-apple-tv-acceptance"></a>

### 3. Qualify navigation, persistence and sessions on Apple TV

The Mac mini / Apple TV operator owns `mira-t35gk`. Prerequisites are the selected signed build and confirmed install channel, an exclusive device window and authorized self-hosted endpoints over DNS and IP. Reconcile the bead's existing dependency on `mira-ui9or` with the rig operator.

Use the Siri Remote to verify that View stays free of administrative controls during sustained idle and that deliberate entry to Edit and Settings preserves focus. Save captures of View, Edit and Settings in the approved private evidence channel. Record the device, tvOS version, build, install channel and results for detail and Back navigation. Verify density, sections, cards and visible metrics through Settings dismissal, backgrounding and relaunch. Exercise refresh and recovery, real login, host and history fetch, session restore and Forget. On tvOS, test explicit self-hosted HTTP roots using both a DNS name and an IP address, and record the result for each. Record the idle duration and remaining all-day or accessibility gaps. [Physical acceptance](https://github.com/andrew-bierman/miradita/issues/10) · [Clean View](https://github.com/andrew-bierman/miradita/issues/6) · [Customization persistence](https://github.com/andrew-bierman/miradita/issues/12) · [Self-hosted authentication](https://github.com/andrew-bierman/miradita/issues/1) · [Session boundaries](https://github.com/andrew-bierman/miradita/issues/9)

<a name="live-provider-qualification"></a>

### 4. Qualify live Homepage and direct Beszel

The provider maintainer owns `mira-52k96` after engineering qualification. The source operator supplies authorized read-only access, deployed versions and matched measurement timestamps. This work can run alongside device qualification once its own prerequisites are met.

For each route, record sanitized exact-SHA evidence comparing source fields with rendered values, units and availability. Include unavailable measurements, rejected authorization and recovery, and layout and import persistence. Any code fix needs affected provider tests, green CI and a reviewed merge. [Homepage parity](https://github.com/andrew-bierman/miradita/issues/4) · [Direct Beszel coverage](https://github.com/andrew-bierman/miradita/issues/2) · [Adapter plan](plans/homepage-beszel-adapter.md)

<a name="reviewer-access-and-review-queues"></a>

### 5. Verify reviewer access and both review queues

Once the selected build is installed, Andrew and the service operator verify the account-free demo and approved connected reviewer journey over ordinary internet. The authorized Apple operator reads back external beta status and tester build availability, then separately records the submitted App Store build, review state and manual-release setting. Log the date, installed build and sanitized outcomes in the release ledger. Keep reviewer access material in its approved channel. The rig operator confirms ownership of this outcome before filing new work. [Reviewer guide](release/reviewer-guide.md) · [Packaging and access](https://github.com/andrew-bierman/miradita/issues/13) · [Release ledger](https://github.com/andrew-bierman/miradita/issues/19)

## Later work

- Expand activity and queue provider coverage after the live provider contract is proved. Retain draft fixture widget work for independent review. [Provider backlog](https://github.com/andrew-bierman/miradita/issues/5) · [Widget prototype](https://github.com/andrew-bierman/miradita/pull/24)
- Complete broader Apple accessibility and localization checks, demo detail coverage and generalized layout acceptance. Keep current-candidate defects with the launch blockers above. [Native polish](https://github.com/andrew-bierman/miradita/issues/11) · [Demo coverage](https://github.com/andrew-bierman/miradita/issues/17) · [Saved layouts](https://github.com/andrew-bierman/miradita/issues/21)
- Keep iCloud sync, Homarr live support, Home Assistant, Android and the iPad storefront workflow outside the first tvOS launch. [iCloud design](https://github.com/andrew-bierman/miradita/issues/20) · [Platform backlog](https://github.com/andrew-bierman/miradita/issues/14) · [iPad workflow draft](https://github.com/andrew-bierman/miradita/pull/28)
