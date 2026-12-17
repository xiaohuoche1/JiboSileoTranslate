#!/usr/bin/env python3
"""Offline beta2 source/package contracts, not UIKit/Foundation/device execution.

Uses only the Python standard library. Plists/PNG chunks/Make assignments are
parsed structurally; Objective-C checks ignore comments and scope selectors to
their implementations. Run: python3 Tests/test_beta2.py
"""
from __future__ import annotations

import binascii
import email.parser
import json
from pathlib import Path
import re
import shlex
import struct
import sys
import unittest
import zlib

ROOT = Path(__file__).resolve().parents[1]
TOKEN = re.compile(r'@?"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|//[^\n]*|/\*.*?\*/', re.S)


def source(name: str) -> str:
    return (ROOT / name).read_text(encoding="utf-8")


def blank(text: str) -> str:
    return re.sub(r"[^\n]", " ", text)


def code(text: str, literals: bool = True) -> str:
    def replace(match: re.Match[str]) -> str:
        value = match.group()
        return blank(value) if not literals or value.startswith(("//", "/*")) else value
    return TOKEN.sub(replace, text)


def block(text: str, start: int) -> str:
    masked = code(text, literals=False)
    depth = 1
    end = start + 1
    while end < len(masked) and depth:
        depth += (masked[end] == "{") - (masked[end] == "}")
        end += 1
    if depth:
        raise AssertionError("Unbalanced source block")
    return code(text[start + 1:end - 1])


def method(text: str, selector: str) -> str:
    masked = code(text, literals=False)
    for match in re.finditer(r"(?m)^\s*[-+]\s*\([^)]+\)\s*(\w+)([^;{]*)\{", masked):
        signature = masked[match.start():match.end() - 1]
        parts = re.findall(r"(\w+)\s*:", signature)
        actual = "".join(part + ":" for part in parts) if parts else match.group(1)
        if actual == selector:
            return block(text, match.end() - 1)
    raise AssertionError(f"Missing implemented selector {selector}")


def function(text: str, name: str) -> str:
    match = re.search(r"\b" + re.escape(name) + r"\s*\([^;{}]*\)\s*\{", code(text, literals=False))
    if not match:
        raise AssertionError(f"Missing implemented function {name}")
    return block(text, match.end() - 1)


def plist(name: str):
    import plistlib
    return plistlib.loads((ROOT / name).read_bytes())


def make_assignments(path: Path) -> dict[str, list[str]]:
    values: dict[str, list[str]] = {}
    text = path.read_text().replace("\\\n", " ")
    for line in text.splitlines():
        match = re.match(r"^\s*([A-Za-z_][\w]*)\s*(\+=|:=|\?=|=)\s*(.*?)\s*(?:#.*)?$", line)
        if match:
            name, operator, value = match.groups()
            tokens = shlex.split(value)
            if operator == "+=":
                values.setdefault(name, []).extend(tokens)
            elif operator != "?=" or name not in values:
                values[name] = tokens
    return values


def png(data: bytes) -> tuple[int, int]:
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise AssertionError("Invalid PNG signature")
    position, image_data, dimensions = 8, bytearray(), None
    types = []
    while position < len(data):
        if position + 12 > len(data):
            raise AssertionError("Truncated PNG chunk")
        length, kind = struct.unpack_from(">I4s", data, position)
        end = position + 8 + length
        if end + 4 > len(data):
            raise AssertionError("Truncated PNG payload")
        payload = data[position + 8:end]
        expected_crc = struct.unpack_from(">I", data, end)[0]
        if binascii.crc32(kind + payload) & 0xFFFFFFFF != expected_crc:
            raise AssertionError("PNG CRC mismatch")
        types.append(kind)
        if kind == b"IHDR":
            if dimensions is not None or length != 13 or len(types) != 1:
                raise AssertionError("Invalid PNG IHDR")
            dimensions = struct.unpack_from(">II", payload)
        elif kind == b"IDAT":
            image_data.extend(payload)
        position = end + 4
        if kind == b"IEND":
            if length or position != len(data):
                raise AssertionError("Trailing PNG data")
            break
    if dimensions is None or not types or types[-1] != b"IEND" or not zlib.decompress(image_data):
        raise AssertionError("Missing PNG image data")
    return dimensions


class Beta2Contracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.prefs = source("Prefs/Prefs.m")
        cls.header = source("Prefs/PSListController.h")
        cls.settings = source("Sources/JBSSettings.m")
        cls.settings_header = source("Sources/JBSSettings.h")
        cls.tweak = source("Sources/Tweak.m")
        cls.reader = source("Sources/JBSReader.m")
        cls.reader_header = source("Sources/JBSReader.h")
        cls.root = plist("Prefs/Resources/Root.plist")
        cls.info = plist("Prefs/Resources/Info.plist")

    def assertEnabledGuard(self, body: str, operation: str):
        operation_position = body.find(operation)
        self.assertGreaterEqual(operation_position, 0, operation)
        guard = body[:operation_position]
        self.assertRegex(guard, r"if\s*\([^;{}]*!\s*JBSSettingsEnabled\s*\(\s*\)[^;{}]*\)\s*(?:\{[^{}]*?\breturn\b|return\b)")

    def test_real_preferences_superclass_and_principal(self):
        principal = self.info["NSPrincipalClass"]
        self.assertRegex(code(self.prefs), r"@interface\s+" + re.escape(principal) + r"\s*:\s*PSListController\b")
        self.assertRegex(code(self.header), r"@interface\s+PSListController\s*:\s*PSViewController\b")
        self.assertNotRegex(code(self.header), r"@interface\s+PSListController[^@]*\{")
        self.assertNotRegex(code(self.prefs + self.header), r"objc_allocateClassPair|@implementation\s+PSListController\b")
        self.assertEqual(self.info["CFBundleExecutable"], "JBSTPrefs")
        self.assertEqual(self.info["CFBundleIdentifier"], "com.jiboteng.sileotranslate.prefs")

    def test_inherited_specifier_cache_and_reload(self):
        body = method(self.prefs, "specifiers")
        self.assertRegex(body, r'class_getInstanceVariable\s*\(\s*PSListController\.class\s*,\s*"_specifiers"')
        self.assertIn("object_getIvar", body)
        self.assertRegex(body, r"object_setIvar(?:WithStrongDefault)?\s*\(")
        self.assertRegex(body, r'loadSpecifiersFromPlistName\s*:\s*@"Root"\s+target\s*:\s*self')
        self.assertNotRegex(code(self.prefs + self.header), r"@property[^;]*\b_specifiers\b|\bNSArray\s*\*\s*_specifiers\b")
        appear = method(self.prefs, "viewWillAppear:")
        self.assertIn("JBSSettingsReload", appear)
        self.assertIn("reloadSpecifiers", appear)

    def test_root_switch_selector_mapping(self):
        rows = self.root["items"]
        switches = [row for row in rows if row.get("cell") == "PSSwitchCell"]
        self.assertEqual(len(switches), 1)
        switch = switches[0]
        self.assertEqual(switch["key"], "Enabled")
        self.assertIs(switch["default"], True)
        self.assertNotIn("defaults", switch)
        self.assertEqual(switch["get"], "getEnabled:")
        self.assertEqual(switch["set"], "setEnabled:specifier:")
        self.assertIn("JBSSettingsEnabled", method(self.prefs, switch["get"]))
        setter = method(self.prefs, switch["set"])
        self.assertIn("JBSSettingsSetEnabled", setter)
        self.assertIn("JBSSettingsEnabled", setter)
        self.assertIn("refreshEnabledSpecifier:", setter)
        self.assertIn("showSettingsWriteFailure", setter)
        self.assertIn("UIAlertController", method(self.prefs, "showSettingsWriteFailure"))
        refresh = method(self.prefs, "refreshEnabledSpecifier:enabled:")
        self.assertIn("setOn:", refresh)
        self.assertIn("reloadSpecifier:", refresh)

    def test_loader_bundle_mapping(self):
        entry = plist("layout/Library/PreferenceLoader/Preferences/JBSTPrefs.plist")["entry"]
        self.assertEqual(entry["cell"], "PSLinkCell")
        self.assertEqual(entry["bundle"], self.info["CFBundleExecutable"])
        self.assertEqual(entry["detail"], self.info["NSPrincipalClass"])
        self.assertEqual(entry["icon"], self.info["CFBundleIconFile"])
        self.assertEqual(entry["icon"], "JBSTIcon-v2.png")

    def test_icons_dimensions_integrity_and_identical_sources(self):
        loader = ROOT / "layout/Library/PreferenceLoader/Preferences"
        bundle = ROOT / "Prefs/Resources"
        for suffix, size in (("", 29), ("@2x", 58), ("@3x", 87)):
            with self.subTest(scale=suffix or "1x"):
                name = f"JBSTIcon-v2{suffix}.png"
                data = (loader / name).read_bytes()
                self.assertEqual(png(data), (size, size))
                self.assertEqual(data, (bundle / name).read_bytes(), "Loader and bundle icons must have identical bytes per scale")

    def test_both_build_targets_use_the_same_settings_source(self):
        makefiles = [ROOT / "Makefile"]
        if (ROOT / "Prefs/Makefile").exists():
            makefiles.append(ROOT / "Prefs/Makefile")
        targets = {}
        for path in makefiles:
            values = make_assignments(path)
            for kind in ("TWEAK_NAME", "BUNDLE_NAME"):
                for name in values.get(kind, []):
                    targets[name] = (path, values)
        self.assertIn("JiboSileoTranslate", targets)
        self.assertIn("JBSTPrefs", targets)
        for name, expected in (("JiboSileoTranslate", {"Sources/Tweak.m", "Sources/JBSReader.m", "Engine/JBSTranslator.m", "Sources/JBSSettings.m"}),
                               ("JBSTPrefs", {"Prefs/Prefs.m", "Sources/JBSSettings.m"})):
            path, values = targets[name]
            files = {(path.parent / item).resolve().relative_to(ROOT).as_posix()
                     for item in values.get(name + "_FILES", [])}
            self.assertTrue(expected <= files, (name, files))
            flags = values.get(name + "_CFLAGS", [])
            self.assertTrue({"-fobjc-arc", "-Wall", "-Wextra", "-Werror"} <= set(flags), (name, flags))
        _, prefs = targets["JBSTPrefs"]
        self.assertIn("/Library/PreferenceBundles", prefs.get("JBSTPrefs_INSTALL_PATH", []))
        linking = " ".join(" ".join(value) for key, value in prefs.items()
                           if "FRAMEWORK" in key or key.endswith("LDFLAGS"))
        self.assertRegex(linking, r"\bPreferences\b")
        self.assertFalse(list((ROOT / "layout").rglob("*.framework")), "Never ship a fake Preferences.framework")
        top = make_assignments(ROOT / "Makefile")
        self.assertEqual(set(top["ARCHS"]), {"arm64", "arm64e"})
        self.assertTrue(any(value.endswith(":15.0") for value in top["TARGET"]))
        build_code = "\n".join(path.read_text() for path in makefiles)
        self.assertIn("rootless", build_code)
        self.assertIn("roothide", build_code)

    def test_one_private_settings_file_not_sileo_consent_defaults(self):
        for text in (self.prefs, self.settings):
            self.assertNotRegex(code(text), r"\b(?:NSUserDefaults|CFPreferences\w*|NSURLSession|NSURLConnection)\b")
        self.assertNotIn("writeToFile", code(self.prefs))
        self.assertNotIn("JBSConsentKey", code(self.settings))
        production = re.sub(r"#ifdef\s+JBS_SETTINGS_TESTING\b.*?#else\b(.*?)#endif\b", r"\1", self.settings, flags=re.S)
        production = code(production)
        self.assertNotIn("JBS_SETTINGS_TEST_PATH", production)
        self.assertRegex(production, r'NSHomeDirectoryForUser\s*\(\s*@"mobile"\s*\)')
        self.assertIn("Library/Preferences/com.jiboteng.sileotranslate.controls.plist", production)
        self.assertNotRegex(production, r"/var/jb|/private/preboot|\.jbroot|NSHomeDirectory\s*\(")
        self.assertEqual(len(re.findall(r"\bwriteToFile\s*:", production)), 1)
        self.assertIn("JBSConsentKey", code(self.tweak))
        for body in (method(self.tweak, "settingsChanged"), method(self.reader, "disableTranslation")):
            self.assertNotRegex(body, r"NSUserDefaults|removeObjectForKey|setBool:")

    def test_settings_api_fail_closed_and_atomic_preservation(self):
        for name, result in (("JBSSettingsEnabled", "BOOL"), ("JBSSettingsReload", "void"), ("JBSSettingsSetEnabled", "BOOL")):
            self.assertRegex(code(self.settings_header), r"\b" + result + r"\s+" + name + r"\s*\(")
            function(self.settings, name)
        read = function(self.settings, "JBSSettingsRead")
        self.assertIn("NSFileReadNoSuchFileError", read)
        self.assertIn("NSDictionary.class", read)
        decode = function(self.settings, "JBSSettingsDecode")
        self.assertRegex(decode, r"if\s*\(\s*!valid\s*\)\s*(?:\{\s*)?return\s+NO")
        self.assertIn("NSNumber.class", decode)
        self.assertRegex(decode, r"!value\s*\?\s*YES")
        setter = function(self.settings, "JBSSettingsSetEnabled")
        self.assertIn("JBSSettingsRead", setter)
        self.assertIn("mutableCopy", setter)
        self.assertIn("NSDataWritingAtomic", setter)
        self.assertGreaterEqual(setter.count("JBSSettingsReload"), 2)
        self.assertLess(setter.index("writeToFile:"), setter.index("CFNotificationCenterPostNotification"))
        self.assertLess(setter.rindex("JBSSettingsReload"), setter.index("CFNotificationCenterPostNotification"))

    def test_disabled_entry_points_do_not_create_reader_or_consent(self):
        self.assertEnabledGuard(method(self.tweak, "attach"), "buttonWithType:")
        tap = method(self.tweak, "tap")
        self.assertEnabledGuard(tap, "JBSCollect")
        self.assertEnabledGuard(method(self.tweak, "openReader:"), "initWithText:")
        # A delayed consent action must also reject a stale disable/re-enable.
        self.assertIn("settingsGeneration", tap)
        self.assertRegex(tap, r"(?:!=|==)")
        consent_position = tap.find("setBool:")
        self.assertGreater(consent_position, 0)
        before_consent = tap[:consent_position]
        self.assertGreaterEqual(before_consent.count("JBSSettingsEnabled"), 2)
        self.assertIn("settingsGeneration", before_consent)

    def test_darwin_changes_remove_only_owned_ui_and_cancel_reader(self):
        tweak = code(self.tweak)
        self.assertIn("CFNotificationCenterAddObserver", tweak)
        self.assertIn("JBSSettingsDarwinNotification", tweak)
        self.assertIn("JBSSettingsReload", tweak)
        self.assertIn("dispatch_get_main_queue", tweak)
        self.assertIn("weakObjectsHashTable", tweak)
        changed = method(self.tweak, "settingsChanged")
        self.assertIn("JBSSettingsEnabled", changed)
        self.assertIn("settingsGeneration", changed)
        self.assertIn("disableTranslation", changed)
        self.assertIn("removeFromSuperview", changed)
        self.assertIn("ownedModal", changed)
        self.assertIn("dismissViewControllerAnimated:", changed)
        self.assertNotRegex(changed, r"removeArrangedSubview\s*:\s*purchase\b")

    def test_reader_disable_cancels_and_blocks_requests_and_stale_completion(self):
        self.assertRegex(code(self.reader_header), r"-\s*\(\s*void\s*\)\s*disableTranslation\s*;")
        disabled = method(self.reader, "disableTranslation")
        self.assertRegex(disabled, r"\[\s*self\.translator\s+cancel\s*\]")
        self.assertRegex(disabled, r"(?:\.enabled\s*=\s*NO|rightBarButtonItem\s*=\s*nil)")
        start = method(self.reader, "start")
        self.assertEnabledGuard(start, "translateText:")
        callback = start[start.index("completion:"):]
        self.assertIn("JBSSettingsEnabled", callback)
        self.assertRegex(callback, r"\breturn\b")
        self.assertIn("dataDetectorTypes", code(self.reader))

    def test_durable_disable_invalidates_only_changed_sessions(self):
        writer = function(self.settings, "JBSSettingsSetEnabled")
        self.assertRegex(writer, r'if\s*\(\s*!enabled\s*\)\s*next\[@"DisableToken"\]\s*=\s*NSUUID\.UUID\.UUIDString')
        self.assertIn('JBSSettingsDisableToken', code(self.settings_header))
        changed = method(self.tweak, "settingsChanged")
        self.assertIn('JBSSettingsDisableToken()', changed)
        self.assertIn('isEqualToString:token', changed)
        # No-op foreground refresh exits before incrementing or cancelling UI.
        self.assertLess(changed.index('if (!changed)'), changed.index('++self.settingsGeneration'))
        self.assertLess(changed.index('++self.settingsGeneration'), changed.index('disableTranslation'))
        for selector in ('start',):
            body = method(self.reader, selector)
            self.assertIn('self.disableToken isEqualToString:JBSSettingsDisableToken()', body)
            self.assertIn('s.disableToken isEqualToString:JBSSettingsDisableToken()', body)
        tap = method(self.tweak, 'tap')
        self.assertIn('[weakSelf settingsChanged]', tap)
        build = source('Makefile')
        self.assertLess(build.index('"$(THEOS_BIN_PATH)/convert_xml_plist.sh"'), build.index('/usr/bin/codesign --force --sign - --timestamp=none --identifier com.jiboteng.sileotranslate.prefs'))

    def test_version_dependencies_and_honest_privacy_copy(self):
        control = email.parser.Parser().parsestr(source("control"))
        self.assertEqual(control["Package"], "com.jiboteng.sileotranslate")
        self.assertEqual(control["Version"], "0.1.0-beta2")
        dependencies = control["Depends"].lower()
        for name in ("preferenceloader", "firmware", "mobilesubstrate", "ellekit"):
            self.assertIn(name, dependencies)
        self.assertRegex(dependencies, r"firmware\s*\(\s*>=\s*15\.0\s*\)")
        self.assertRegex(dependencies, r"firmware\s*\(\s*<<\s*17\.3\.2\s*\)")
        self.assertEqual(self.info["CFBundleShortVersionString"], "0.1.0")
        self.assertEqual(str(self.info["CFBundleVersion"]), "2")
        strings = "\n".join(value for row in self.root["items"] for value in row.values() if isinstance(value, str))
        for text in ("0.1.0-beta2", "MyMemory", "IP", "隐私同意", "不联网", "原生正文", "图片"):
            self.assertIn(text, strings)
        self.assertNotIn("0.1.0-beta1", code(self.tweak))
        self.assertEqual(plist("JiboSileoTranslate.plist"), {"Filter": {"Bundles": ["org.coolstar.SileoStore"]}})


if __name__ == "__main__":
    result = unittest.TextTestRunner(verbosity=2, stream=sys.stderr).run(
        unittest.defaultTestLoader.loadTestsFromTestCase(Beta2Contracts))
    print(json.dumps({"beta2_static_tests": result.testsRun,
                      "failures": len(result.failures), "errors": len(result.errors),
                      "foundation_executed": False, "device_tested": False,
                      "network": "none", "success": result.wasSuccessful()}, ensure_ascii=False))
    raise SystemExit(0 if result.wasSuccessful() else 1)
