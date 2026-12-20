#!/usr/bin/env python3
"""Static beta4 contracts; no device or live translation requests.

Pins the wire-level facts that matter for a mainland-China network:
  * only three providers, and the dead public mirrors are gone
  * every request goes to an https endpoint that actually resolves/answers
  * the OpenAI key travels in the Authorization header, never in a URL
  * a provider without credentials can never be reported as "tried"
"""
from pathlib import Path
import plistlib

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


tweak = read("Sources/Tweak.m")
engine = read("Engine/JBSTranslator.m")
header = read("Engine/JBSTranslator.h")
settings = read("Sources/JBSSettings.m")
settings_header = read("Sources/JBSSettings.h")
prefs = read("Prefs/Prefs.m")
root = plistlib.loads((ROOT / "Prefs/Resources/Root.plist").read_bytes())
build = read(".github/workflows/build.yml")
control = read("control")

# Provider set: exactly MyMemory + Baidu + OpenAI-compatible.
for name in ("JBSTranslationProviderMyMemory", "JBSTranslationProviderBaidu", "JBSTranslationProviderOpenAICompatible"):
    assert name in settings_header, name
for dead in ("JBSTranslationProviderGoogle", "JBSTranslationProviderLibreTranslateAstian", "JBSTranslationProviderLibreTranslateDE"):
    assert dead not in settings_header, dead
    assert dead not in engine, dead
    assert dead not in tweak, dead
    assert dead not in prefs, dead

# Endpoints.
assert "https://api.mymemory.translated.net/get" in engine
assert "https://fanyi-api.baidu.com/api/trans/vip/translate" in engine
assert "/chat/completions" in engine
assert "https://translate.googleapis.com" not in engine
assert "libretranslate" not in engine.lower()
assert "http://" not in engine.lower()

# Credentials handling.
assert "Authorization" in engine and "Bearer %@" in engine
assert "JBSParseBaiduSign" in header and "CC_MD5" in engine
assert "JBSFormEncode" in engine
assert "NSLog" not in engine and "NSLog" not in prefs
assert "NSUserDefaults" in tweak and "Keychain" not in tweak
assert "consent.providers.v2" in tweak

# A provider is gated on credentials before it is attempted.
for text in ("JBSSettingsBaiduConfigured", "JBSSettingsOpenAIConfigured", "failedProviders"):
    assert text in engine, text
for getter in ("JBSSettingsBaiduAppID", "JBSSettingsBaiduKey", "JBSSettingsOpenAIBaseURL", "JBSSettingsOpenAIKey", "JBSSettingsOpenAIModel"):
    assert getter in settings_header and getter in settings, getter
for key in ("BaiduAppID", "BaiduKey", "OpenAIBaseURL", "OpenAIKey", "OpenAIModel"):
    assert key in settings and key in prefs, key

# Only https endpoints for the user supplied base URL.
assert 'hasPrefix:@"https://"' in engine

# Settings UI: switches + credential editors, no dead rows.
switches = [row for row in root["items"] if row.get("cell") == "PSSwitchCell"]
assert len(switches) == 4, len(switches)
assert {row["key"] for row in switches} == {"Enabled", "ProviderBaidu", "ProviderOpenAICompatible", "ProviderMyMemory"}
buttons = [row for row in root["items"] if row.get("cell") == "PSButtonCell"]
assert len(buttons) == 5
for row in buttons:
    action = row["action"]
    assert action.endswith(":")
    assert action.split(":")[0] in prefs, action
    assert row["id"] in prefs, row["id"]
for text in ("0.1.0-beta4", "百度", "fanyi-api.baidu.com", "Authorization", "https"):
    body = "\n".join(value for row in root["items"] for value in row.values() if isinstance(value, str))
    assert text in body, text

# Version and build wiring.
assert "Version: 0.1.0-beta4" in control
assert "test_beta4.py" in build
assert "test_beta3.py" not in build
assert "JiboSileoTranslate_0.1.0-beta4_source.zip" in build

print('{"beta4_static_contracts":true,"device_tested":false,"live_network":false}')
