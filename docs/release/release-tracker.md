# Release Tracker Ledger (Product Scope & Acceptance)

Owner issue: [#19](https://github.com/andrew-bierman/miradita/issues/19) · Readiness register: [release-readiness.md](release-readiness.md)

| Ask | Repo Implementation & Docs | Automated Coverage | Remaining External / Device Gate |
| --- | --- | --- | --- |
| `#1` Real auth & self-hosted HTTP/DNS | `BeszelSession`, `SourceAuthorization`, `KeychainSessionTokenStore` | `BeszelSessionTests`, `SourceAuthorizationTests`, `ProductionRedirectTests` | Live upstream & physical TV auth |
| `#2` Beszel data/chart/history | `BeszelClient`, `BeszelMetrics`, `HostMetricChartCatalog` | `BeszelHardwareTests`, `BeszelMetricsTests`, `DashboardHostChartTests` | Live multi-host memory/hardware parity |
| `#3` Config-driven frontend & policy | `CapabilityPolicy`, `DashboardConfiguration`, `DeploymentConfiguration` | `CapabilityPolicyTests`, `ConfigurationTests`, `WidgetContract` | Disabled-feature UI matrix on hardware |
| `#4` Homepage parity | `HomepageLayoutInventory`, `HomepageBeszelAdapter`, `SourceDocument`, `docs/homepage-parity-inventory.md` | `HomepageSourceParityTests`, `HomepageLayoutInventoryTests`, `HomepageBeszelAdapterTests`, `BoardImportReportTests` | Live authorized Homepage board & physical TV |
| `#5` Activity & queue contracts | `AgentActivity`, `AgentActivitySnapshots`, `OperationalSnapshots`, `docs/activity-queue-contracts.md` | `ActivityQueueContractTests`, `AgentActivityTests`, `ActivityRequestOwnershipTests` | Live `codex` / `claude-code` collector & TV |
| `#6` Clean View / Edit modes | `DashboardViewMode`, `PassiveDashboardInteraction`, `DashboardIdlePolicy`, `docs/view-edit-modes.md` | `ViewModeUITests`, `FlowStateUITests`, `DashboardViewEditContractTests`, `DashboardIdleTimerLeaseTests` | Physical TV remote & sustained idle check |
| `#7` Settings & remote config | `DashboardSettingsView`, `SourceConnectionSettingsView`, `SavedLayoutsView` | `DashboardLaunchConfigurationTests`, `SessionPersistenceUITests` | Physical TV Settings navigation |
| `#8` Refresh & recovery lifecycle | `DashboardStore`, `OperationalStore`, `FailureValuePolicy`, `docs/refresh-recovery-lifecycle.md` | `RefreshRecoveryLifecycleTests`, `PollLifecycleTests`, `OperationalDomainFailureTests`, `StreamCancellationTests` | 15-min physical TV passive-View soak |
| `#9` Session security & persistence | `KeychainSessionTokenStore`, `KeychainSourceCredentialStore`, `UserDefaultsStorageBudget`, `docs/session-security-boundaries.md` | `SessionSecurityBoundaryTests`, `KeychainSessionTokenStoreTests`, `KeychainSourceCredentialStoreTests`, `UserDefaultsStorageBudgetTests` | Physical TV restore/forget/re-login |
| `#10` Full E2E & screenshot matrix | `scripts/e2e`, `tools/verify_tvos_receipt.py` | `test_workflow_e2e.py`, `test_e2e_script.py`, `test_tvos_receipt.py` | Complete physical TV screenshot receipt |
| `#12` Customization | `DashboardLayoutDraft`, `DashboardLayoutEditor`, `docs/dashboard-customization.md` | `DashboardCustomizationContractTests`, `CustomizationPersistenceTests`, `CardFieldSelectionTests`, `DashboardLayoutDraftTests` | Physical TV small-group Edit layout fix |
| `#18` Branding & store presentation | `Miradita.xcodeproj`, `docs/branding/`, `.github/asc-submit.json`, `docs/release/branding-store-checklist.md` | `test_branding_store_config.py`, `check-export-compliance.py` | App Review approval & TestFlight install |
| `#21` Multiple saved layouts | `DashboardLayoutCollection`, `NamedDashboardLayout`, `LayoutPresets`, `docs/multiple-saved-layouts.md` | `MultipleLayoutsContractTests`, `NamedLayoutTests`, `LayoutPresetsTests`, `WidgetKitchenSinkContractTests` | Physical TV Everyday/Kitchen Sink & `#20` sync |
