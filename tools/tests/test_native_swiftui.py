"""Text guards for native SwiftUI chrome and for type names shared by single-module app targets."""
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

# Swift sources that project.yml compiles into one module per app target. SwiftPM builds
# DashboardCore as its own module, so `swift test` cannot see a name declared on both sides.
APP_MODULES = {
    "Miradita, MiraditaMobile, MiraditaMac": ("App", "Sources/DashboardCore"),
    "MiraditaWatch": ("WatchApp", "Sources/DashboardCore", "App/MetricFormatting.swift"),
    "MiraditaVision": ("VisionApp", "Sources/DashboardCore", "App/DashboardDesign.swift",
                       "App/HostMetricsDetail.swift", "App/MetricFormatting.swift"),
}

# File-scope declarations start at column 0 here; nested ones are indented.
TYPE_DECLARATION = re.compile(
    r"^(?P<modifiers>(?:@?\w+(?:\([^()\n]*\))?[ \t]+)*)"
    r"(?:struct|class|enum|actor|protocol|typealias)[ \t]+(?P<name>\w+)", re.M)
# File-private names cannot clash across files, and `import struct Module.Name` declares nothing.
IGNORED_MODIFIERS = {"private", "fileprivate", "import"}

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


def duplicate_types(sources):
    """Report type names declared at file scope in more than one of `sources` ({path: text})."""
    declared = {}
    for path, source in sources.items():
        code = strip_comments(source)
        for match in TYPE_DECLARATION.finditer(code):
            if IGNORED_MODIFIERS.isdisjoint(match["modifiers"].split()):
                line = code.count("\n", 0, match.start()) + 1
                # One file may declare a name once per `#if` branch.
                declared.setdefault(match["name"], {}).setdefault(path, line)
    return [f"{name}: " + ", ".join(f"{path}:{line}" for path, line in places.items())
            for name, places in sorted(declared.items()) if len(places) > 1]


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


class AppModuleTests(unittest.TestCase):
    def test_app_targets_declare_each_type_once(self):
        for targets, paths in APP_MODULES.items():
            with self.subTest(targets=targets):
                sources = {}
                for path in paths:
                    location = ROOT / path
                    files = [location] if location.is_file() else sorted(location.rglob("*.swift"))
                    self.assertTrue(files, f"no Swift sources found in {path}")
                    for file in files:
                        sources[file.relative_to(ROOT).as_posix()] = file.read_text(encoding="utf-8")
                found = duplicate_types(sources)
                if found:
                    self.fail("\ntypes declared twice in one app module; rename or delete one:\n" + "\n".join(found))


class ProjectReferenceTests(unittest.TestCase):
    def test_every_app_source_is_in_the_committed_project(self):
        # App targets build from Miradita.xcodeproj, so a file it lacks passes `swift test` and
        # breaks (or silently drops out of) the app. Regenerate with `xcodegen generate`.
        project = (ROOT / "Miradita.xcodeproj/project.pbxproj").read_text()
        directories = ("App", "WatchApp", "VisionApp", "Sources/DashboardCore",
                       "UITests", "MacUITests", "MobileUITests", "WatchUITests")
        excluded = set(re.findall(r'"([^"*]+\.swift)"', " ".join(
            re.findall(r"excludes: \[(.*)\]", (ROOT / "project.yml").read_text()))))
        missing = [str(path.relative_to(ROOT))
                   for directory in directories
                   for path in sorted((ROOT / directory).rglob("*.swift"))
                   if path.name not in excluded and f"/* {path.name} */" not in project]
        self.assertEqual(missing, [])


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

    def test_duplicate_types_are_detected(self):
        core = "import SwiftUI\n\npublic struct Card<S: Shape>: View {}\n"
        for declaration in [
            "struct Card: View {}",
            "struct Card<Content: View>: View {}",
            "@MainActor @Observable final class Card {}",
            "@available(iOS 17, *) public enum Card {}",
            "@MainActor\nactor Card {}",
            "protocol Card {}",
            "typealias Card = Int",
            "#if os(iOS)\nstruct Card {}\n#else\nstruct Card {}\n#endif",
        ]:
            with self.subTest(declaration=declaration):
                found = duplicate_types({"Core/Card.swift": core, "App/Card.swift": declaration})
                self.assertEqual(len(found), 1)
                self.assertRegex(found[0], r"^Card: Core/Card\.swift:3, App/Card\.swift:[12]$")

    def test_duplicate_types_ignore_names_that_cannot_clash(self):
        core = "public struct Card {}\n"
        for declaration in [
            "private struct Card {}",
            "fileprivate final class Card {}",
            "@MainActor private struct Card {}",
            "enum Example {\n    struct Card {}\n}",
            "extension Card {}",
            "import struct Card.Suit",
            "struct CardView {}",
            "// struct Card {}",
            "/*\nstruct Card {}\n*/",
            'let example = """\nstruct Card {}\n"""',
        ]:
            with self.subTest(declaration=declaration):
                self.assertEqual(duplicate_types({"Core/Card.swift": core, "App/Card.swift": declaration}), [])
        branches = "#if os(iOS)\nstruct Card {}\n#else\nstruct Card {}\n#endif"
        self.assertEqual(duplicate_types({"App/Card.swift": branches}), [])


if __name__ == "__main__":
    unittest.main()
