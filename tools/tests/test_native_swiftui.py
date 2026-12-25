"""Text guard for native SwiftUI navigation and scrolling chrome."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIRS = ("App", "VisionApp", "WatchApp")
# tvOS immersive View mode is the one place that may hide the navigation bar.
HIDDEN_BAR_EXCEPTION = "App/DashboardViewMode.swift"

HIDDEN_BAR = "hidden navigation bar"
TOP_INSET = "top safeAreaInset"
PINNED_VIEWS = "pinnedViews"
NAVIGATION_VIEW = "NavigationView"

# name: (pattern, native replacement)
RULES = {
    HIDDEN_BAR: (
        # Also matches conditional forms such as `shows ? .visible : .hidden`.
        re.compile(r"\.toolbar(?:Visibility)?\s*\((?:[^()]|\([^()]*\))*?\.hidden\b"
                   r"(?:[^()]|\([^()]*\))*?\bfor:[^()]*?\.navigationBar\b"),
        "keep the NavigationStack bar and use .navigationTitle/.editorTitle with .toolbar",
    ),
    TOP_INSET: (
        re.compile(r"\.safeAreaInset\s*\(\s*edge:\s*\.top\b"),
        "use .toolbar for actions and make guidance the first row inside the ScrollView/List/Form",
    ),
    PINNED_VIEWS: (
        re.compile(r"\bpinnedViews\s*:"),
        "use List or Form with Section headers, or let the header scroll",
    ),
    NAVIGATION_VIEW: (
        re.compile(r"\bNavigationView\b"),
        "use NavigationStack",
    ),
}

TOKEN = re.compile(r'"""(?:\\.|[^\\])*?"""|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*', re.S)
BLOCK_EDGE = re.compile(r"/\*|\*/")


def strip_comments(source):
    """Blank comments and string literals, keeping offsets and line numbers."""
    output, position = [], 0
    while match := TOKEN.search(source, position):
        end = match.end()
        if match.group() == "/*":  # Swift block comments nest.
            depth = 1
            while depth:
                edge = BLOCK_EDGE.search(source, end)
                if edge is None:
                    end = len(source)
                    break
                depth += 1 if edge.group() == "/*" else -1
                end = edge.end()
        output.append(source[position:match.start()])
        output.append(re.sub(r"[^\n]", " ", source[match.start():end]))
        position = end
    output.append(source[position:])
    return "".join(output)


def violations(rule, path, source):
    if rule == HIDDEN_BAR and path == HIDDEN_BAR_EXCEPTION:
        return []
    pattern, replacement = RULES[rule]
    code = strip_comments(source)
    return [f"{path}:{code.count(chr(10), 0, match.start()) + 1}: {rule}; {replacement}"
            for match in pattern.finditer(code)]


class NativeSwiftUISourceTests(unittest.TestCase):
    def test_sources_use_native_chrome(self):
        for directory in SOURCE_DIRS:
            files = sorted((ROOT / directory).rglob("*.swift"))
            self.assertTrue(files, f"no Swift sources found in {directory}/")
            sources = {file.relative_to(ROOT).as_posix(): file.read_text(encoding="utf-8") for file in files}
            for rule in RULES:
                with self.subTest(directory=directory, rule=rule):
                    found = [item for path, source in sources.items() for item in violations(rule, path, source)]
                    if found:
                        self.fail("\n" + "\n".join(found))


class CheckerTests(unittest.TestCase):
    def assert_detects(self, rule, violating, clean):
        for snippet in violating:
            with self.subTest(violating=snippet):
                found = violations(rule, "App/Example.swift", "import SwiftUI\n" + snippet)
                self.assertEqual(len(found), 1)
                self.assertTrue(found[0].startswith("App/Example.swift:2: "), found[0])
                self.assertIn(RULES[rule][1], found[0])
        for snippet in clean:
            with self.subTest(clean=snippet):
                self.assertEqual(violations(rule, "App/Example.swift", snippet), [])

    def test_hidden_navigation_bar(self):
        conditional = ".toolbar(showsToolbar ? .visible : .hidden, for: .navigationBar)"
        self.assert_detects(HIDDEN_BAR, [
            ".toolbar(.hidden, for: .navigationBar)",
            ".toolbar(\n    .hidden,\n    for: .navigationBar\n)",
            ".toolbar(shows(card) ? .visible : .hidden, for: .navigationBar)",
            ".toolbarVisibility(.hidden, for: .navigationBar)",
            conditional,
        ], [
            ".toolbar(.visible, for: .navigationBar)",
            ".toolbar(.hidden, for: .tabBar)",
            ".toolbar { Button(\"Done\") {} }\n.scrollIndicators(.hidden)",
        ])
        self.assertEqual(violations(HIDDEN_BAR, HIDDEN_BAR_EXCEPTION, conditional), [])
        self.assertEqual(len(violations(HIDDEN_BAR, "VisionApp/DashboardViewMode.swift", conditional)), 1)

    def test_top_safe_area_inset(self):
        self.assert_detects(TOP_INSET,
                            [".safeAreaInset(edge: .top) { header }",
                             ".safeAreaInset(\n    edge: .top, spacing: 0) { header }"],
                            [".safeAreaInset(edge: .bottom) { status }"])

    def test_pinned_views(self):
        self.assert_detects(PINNED_VIEWS,
                            ["LazyVStack(pinnedViews: [.sectionHeaders]) { rows }"],
                            ["LazyVStack(spacing: 8) { rows }"])

    def test_navigation_view(self):
        self.assert_detects(NAVIGATION_VIEW,
                            ["NavigationView { content }"],
                            ["NavigationStack { content }", "MyNavigationViewModel()"])

    def test_comments_and_strings_are_ignored_without_losing_code(self):
        self.assert_detects(NAVIGATION_VIEW, [
            'let url = "https://example.com"; NavigationView { }',
            "/* outer /* inner */ still a comment */ NavigationView { }",
        ], [
            "// NavigationView { }",
            "/* outer /* inner */ NavigationView { } */",
            'Text("NavigationView")',
            '"""\nNavigationView\n"""',
        ])


if __name__ == "__main__":
    unittest.main()
