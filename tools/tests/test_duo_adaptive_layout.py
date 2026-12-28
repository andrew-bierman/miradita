"""Source-level guards for iPhone Duo and large-display layout adaptations."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


def source(path):
    return (ROOT / path).read_text(encoding="utf-8")


class SharedReflowLayoutTests(unittest.TestCase):
    def test_shared_reflow_types_are_internal_and_declared_once(self):
        design = source("App/DashboardDesign.swift")
        for declaration in (
            r"struct\s+DashboardReflowColumnKey\s*:\s*LayoutValueKey",
            r"struct\s+DashboardFoldMetrics\b",
            r"struct\s+DashboardReflowLayout\s*:\s*Layout",
            r"struct\s+DashboardReflowCardGrid\s*<\s*Content\s*:\s*View\s*>\s*:\s*View",
        ):
            with self.subTest(declaration=declaration):
                self.assertRegex(design, declaration)
                self.assertNotRegex(design, r"private\s+" + declaration)

    def test_fold_metrics_include_inactive_and_require_availability(self):
        design = source("App/DashboardDesign.swift")
        self.assertIn("#if os(iOS) && compiler(>=6.4)", design)
        self.assertIn("if #available(iOS 27.1, *)", design)
        self.assertIn("reservedRegions(kind: .division, options: .includeInactive)", design)
        self.assertIn("region.isActive", design)
        self.assertIn("region.margins", design)
        # Fold math lives in Core; App passes the fold geometry through directly.
        self.assertIn("rules.reflowRegions(", design)
        self.assertIn("minimumCardWidth: Double(minimumCardWidth)", design)
        self.assertIn("spacing: Double(gap)", design)
        self.assertIn("division: division", design)
        self.assertRegex(design, r"maxY:\s*Double\(fold\.divisionHeight\)")
        self.assertNotIn("activeFoldPadding", design)
        self.assertNotRegex(design, r"2\s*\*\s*minimumCardWidth\s*\+\s*gap")
        self.assertRegex(design, r"direction\s*==\s*\.rightToLeft")

    def test_card_grid_keeps_compact_and_accessibility_single_column_path(self):
        design = source("App/DashboardDesign.swift")
        self.assertRegex(
            design,
            r"horizontalSizeClass\s*!=\s*\.compact\s*&&\s*!\s*dynamicTypeSize\.isAccessibilitySize",
        )
        self.assertIn("LazyVStack(alignment: .leading, spacing: spacing)", design)

    def test_card_grid_compiles_without_horizontal_size_class_on_macos(self):
        design = source("App/DashboardDesign.swift")
        # horizontalSizeClass is unavailable on macOS; only reference it inside
        # the non-macOS environment declaration and branch.
        self.assertIn("#if !os(macOS)\n    @Environment(\\.horizontalSizeClass)", design)
        self.assertIn("#if os(macOS)", design)
        self.assertRegex(
            design,
            r"#if os\(macOS\)[\s\S]*?if !dynamicTypeSize\.isAccessibilitySize \{\s*reflow\s*\} else \{\s*singleColumn\s*\}",
        )
        # macOS relies on the layout width guard instead of a size class.
        self.assertIn("minimumCardWidth: minimumCardWidth", design)
        self.assertIn("DashboardPresentationRules.touchMinimumCardWidth(for: visualDensity)", design)

    def test_owned_card_screens_use_shared_reflow(self):
        gallery = source("App/WidgetGallery.swift")
        self.assertIn("DashboardReflowCardGrid", gallery)
        self.assertIn(".dashboardReflowColumn(", gallery)
        self.assertIn("#if os(tvOS)", gallery)
        self.assertIn("LazyVGrid", gallery)

        detail = source("App/HostMetricsDetail.swift")
        self.assertIn("DashboardReflowCardGrid", detail)
        self.assertIn(".dashboardReflowColumn(", detail)

    def test_layout_editor_uses_width_aware_columns_on_touch_and_desktop(self):
        editor = source("App/DashboardLayoutEditor.swift")
        self.assertIn("#if !os(tvOS)", editor)
        self.assertRegex(editor, r"let\s+minimumCardWidth:\s*Double\?\s*=\s*DashboardPresentationRules\.touchMinimumCardWidth\(for:")
        self.assertRegex(editor, r"LazyVGrid\(columns:\s*Array\(repeating:\s*GridItem\(\.flexible\(\),\s*spacing:\s*24,\s*alignment:\s*\.top\),\s*count:\s*columns\)")


class SettingsWideLayoutTests(unittest.TestCase):
    def test_settings_uses_split_view_on_ios_without_unbounded_sidebar(self):
        settings = source("App/DashboardSettingsView.swift")
        self.assertIn("#if os(iOS)", settings)
        self.assertIn("NavigationSplitView", settings)
        self.assertIn("navigationSplitViewColumnWidth(min: 260, ideal: 300)", settings)
        self.assertNotRegex(settings, r"navigationSplitViewColumnWidth\([^)]*\bmax:")
        self.assertRegex(settings, r"#else\s+NavigationStack\s*\{")
        # Selection drives the detail column instead of pushing destinations
        # into the sidebar's own stack on regular width.
        self.assertIn("List(selection: splitSelection)", settings)
        # Only regular width selects; compact iPhone pushes through its NavigationStack path.
        self.assertRegex(settings, r"#if os\(iOS\)\s+return horizontalSizeClass == \.regular \? \$selectedRoute : nil\s+#else\s+return nil")
        self.assertIn("NavigationStack(path: compactPath)", settings)
        self.assertRegex(settings, r"if let selectedRoute \{\s*destination\(selectedRoute\)")

    def test_settings_identifiers_are_preserved(self):
        settings = source("App/DashboardSettingsView.swift")
        for identifier in (
            "settings-close",
            "settings-refresh",
            "settings-host-refresh-completed",
            "settings-disconnect",
            "settings-demo-scene",
            "dashboard-settings",
        ):
            with self.subTest(identifier=identifier):
                self.assertIn(f'"{identifier}"', settings)

    def test_settings_routes_still_cover_all_cases(self):
        settings = source("App/DashboardSettingsView.swift")
        for route in (
            "connection",
            "layout",
            "layouts",
            "sources",
            "fields",
            "metrics",
            "syncHistory",
            "advanced",
            "demo",
            "about",
            "developer",
        ):
            with self.subTest(route=route):
                self.assertRegex(settings, rf"route:\s*\.{route}\b|case\s+\.{route}\b")



class RuntimeRefreshAndStateTests(unittest.TestCase):
    """Source-level guards for refresh and selection fixes that Swift tests cannot reach from App/."""

    def test_pull_to_refresh_waits_for_the_refresh_to_finish(self):
        app = source("App/MiraditaApp.swift")
        # A fire-and-forget closure dismisses the spinner immediately.
        self.assertNotRegex(app, r"\.refreshable\s*\{\s*refresh\w*\(\)\s*\}")
        self.assertIn(".refreshable { await refreshAllAndWait() }", app)
        self.assertIn(".refreshable { await refresh() }", app)
        self.assertRegex(app, r"let refresh: \(\) async -> Void")
        self.assertIn("MobileComputersSplitView(store: store, refresh: refreshAllAndWait)", app)
        # The refresh runs in its own task so a cancelled gesture cannot drop results.
        self.assertRegex(app, r"await Task \{ @MainActor in[\s\S]*?\}\.value")

    def test_compact_computers_list_never_keeps_a_vanished_selection(self):
        app = source("App/MiraditaApp.swift")
        match = re.search(r"private func selectFirstHostIfNeeded\(\) \{(.*?)\n    \}", app, re.S)
        self.assertIsNotNone(match)
        body = match.group(1)
        self.assertNotRegex(body, r"guard horizontalSizeClass != \.compact")
        self.assertIn("horizontalSizeClass == .compact ? nil", body)

    def test_homepage_preview_only_clears_its_own_loading_state(self):
        view = source("App/ConfigurationView.swift")
        self.assertIn("@State private var homepagePreview: UUID?", view)
        self.assertIn("homepagePreview = preview", view)
        self.assertIn("defer { if homepagePreview == preview { homepageLoading = false } }", view)
        self.assertNotIn("defer { homepageLoading = false }", view)


class VerticalBarToolbarTests(unittest.TestCase):
    def test_editor_bar_label_adds_symbols_on_ios_only(self):
        settings = source("App/DashboardSettingsView.swift")
        match = re.search(r"struct EditorBarLabel: View \{(.*?)\n\}", settings, re.S)
        self.assertIsNotNone(match)
        body = match.group(1)
        self.assertIn("let systemImage: String?", body)
        self.assertRegex(body, r"#if os\(tvOS\)\s+Label\(title, systemImage: systemImage \?\? \"circle\"\)\.labelStyle\(\.titleOnly\)")
        self.assertRegex(body, r"#elseif os\(iOS\)[\s\S]*?Label\(title, systemImage: systemImage\)")
        self.assertRegex(body, r"#else\s+Text\(title\)")

    def test_dashboard_toolbar_gates_ios_27_vertical_bar_apis(self):
        view_mode = source("App/DashboardViewMode.swift")
        self.assertIn("#if os(iOS) && compiler(>=6.4)", view_mode)
        self.assertIn("if #available(iOS 27, *)", view_mode)
        self.assertIn("if #available(iOS 27.1, *)", view_mode)
        self.assertIn("ToolbarItem(placement: .topBarPinnedTrailing)", view_mode)
        self.assertIn(".visibilityPriority(.high)", view_mode)
        self.assertIn(".toolbarVerticalCompressionBehavior(.prefersToolbarItems)", view_mode)
        self.assertIn("viewModeStandardItems", view_mode)
        self.assertIn('Button("Done", systemImage: "checkmark")', view_mode)
        self.assertNotIn('"dashboard-refresh"', view_mode)
        self.assertNotIn('Button("Refresh"', view_mode)

    def test_layout_editor_gates_ios_27_priority(self):
        editor = source("App/DashboardLayoutEditor.swift")
        self.assertIn("#if os(iOS) && compiler(>=6.4)", editor)
        self.assertIn("if #available(iOS 27, *)", editor)
        self.assertIn(".visibilityPriority(.high)", editor)
        self.assertIn('EditorBarLabel("Cancel", systemImage: "xmark")', editor)
        self.assertIn('EditorBarLabel("Done", systemImage: "checkmark")', editor)

    def test_ios_toolbar_buttons_provide_title_and_symbol(self):
        # Every non-tvOS toolbar action in App/ must supply a symbol via
        # systemImage: or EditorBarLabel(..., systemImage:) for vertical bars.
        bare_button = re.compile(r'\bButton\(\s*"[^"]+"\s*(?:,\s*role:\s*\.\w+\s*)?(?:\{|,\s*action:)')
        bare_editor_label = re.compile(r'EditorBarLabel\(\s*"[^"]+"\s*\)')
        for path in sorted((ROOT / "App").glob("*.swift")):
            text = path.read_text(encoding="utf-8")
            with self.subTest(file=path.name):
                if path.name != "HostMetricsDetail.swift":
                    self.assertIsNone(bare_editor_label.search(text), f"{path.name} has EditorBarLabel without systemImage")
                for match in re.finditer(r"\.toolbar\s*\{", text):
                    depth = 1
                    idx = match.end()
                    while idx < len(text) and depth > 0:
                        if text[idx] == "{":
                            depth += 1
                        elif text[idx] == "}":
                            depth -= 1
                        idx += 1
                    block = text[match.start():idx]
                    # tvOS-only toolbar blocks use title-only labels intentionally.
                    prefix = text[max(0, match.start() - 120):match.start()]
                    if path.name == "DashboardViewMode.swift" and "showsToolbar" in prefix:
                        continue
                    if path.name == "HostMetricsDetail.swift" and "metricSelection" in text[max(0, match.start() - 1200):match.start()]:
                        continue
                    self.assertIsNone(bare_button.search(block), f"{path.name} has bare Button in .toolbar: {block[:200]}")
                    self.assertIsNone(bare_editor_label.search(block), f"{path.name} has EditorBarLabel without systemImage in .toolbar: {block[:200]}")


if __name__ == "__main__":
    unittest.main()
