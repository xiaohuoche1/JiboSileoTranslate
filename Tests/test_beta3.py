#!/usr/bin/env python3
"""Static beta3 contracts; no device or live translation requests."""
from pathlib import Path
import plistlib, re
ROOT=Path(__file__).resolve().parents[1]
def read(path): return (ROOT/path).read_text(encoding='utf-8')
t=read(Path('Sources/Tweak.m')); e=read(Path('Engine/JBSTranslator.m')); s=read(Path('Sources/JBSSettings.m')); h=read(Path('Sources/JBSSettings.h')); p=plistlib.loads((ROOT/'Prefs/Resources/Root.plist').read_bytes())
assert 'JBSTranslationProviderMask' in h
for key in ('ProviderMyMemory','ProviderGoogle','ProviderLibreTranslateAstian','ProviderLibreTranslateDE'):
    assert key in s and key in read(Path('Prefs/Prefs.m'))
rows=[x for x in p['items'] if x.get('cell')=='PSSwitchCell']
assert len(rows)==5
assert {x['key'] for x in rows}=={'Enabled','ProviderMyMemory','ProviderGoogle','ProviderLibreTranslateAstian','ProviderLibreTranslateDE'}
for text in ('https://api.mymemory.translated.net/get','https://translate.googleapis.com/translate_a/single','https://translate.astian.org/translate','https://de.libretranslate.com/translate'):
    assert text in e
for text in ('JBSParseGoogleResponse','JBSParseLibreResponse','HTTPShouldSetCookies=NO','config.URLCache=nil','450','10000','generation!=s.generation','NSURLErrorCancelled'):
    assert text in e or text in read(Path('Sources/JBSReader.m'))
assert 'failedProviders' in e
assert 'setObject:@(providerMask)' in t
assert 'NSUserDefaults' in t and 'Keychain' not in t
assert 'ARCHS = arm64 arm64e' in read(Path('Makefile'))
print('{"beta3_static_contracts":true,"device_tested":false,"live_network":false}')
