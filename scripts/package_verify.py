#!/usr/bin/env python3
"""Static package verification for beta3; no device execution."""
import hashlib,json,plistlib,re,subprocess,sys,tarfile,tempfile
from pathlib import Path
scheme=sys.argv[1]; assert scheme in ('rootless','roothide')
def run(*args):
    result=subprocess.run([str(x) for x in args],text=True,capture_output=True,check=True)
    return result.stdout+result.stderr
packages=list(Path('packages').glob('*.deb')); assert len(packages)==1,packages
out=Path('dist')/f'JiboSileoTranslate_0.1.0-beta3_{scheme}.deb'; out.parent.mkdir(exist_ok=True)
def verify(root):
    bundle=root/'Library/PreferenceBundles/JBSTPrefs.bundle'; exe=bundle/'JBSTPrefs'
    run('/usr/bin/codesign','--verify','--strict','--all-architectures','--verbose=2',bundle)
    assert set(run('xcrun','lipo','-archs',exe).split())=={'arm64','arm64e'}
    assert '/System/Library/PrivateFrameworks/Preferences.framework/Preferences' in run('xcrun','otool','-L',exe)
    info=plistlib.loads((bundle/'Info.plist').read_bytes()); assert info['NSPrincipalClass']=='JBSTPrefsController'
    entry=plistlib.loads((root/'Library/PreferenceLoader/Preferences/JBSTPrefs.plist').read_bytes())['entry']
    assert entry.get('bundle')=='JBSTPrefs' and entry.get('detail')=='JBSTPrefsController' and entry.get('icon')=='JBSTIcon-v2.png' and entry.get('cell')=='PSLinkCell'
    spec=plistlib.loads((bundle/'Root.plist').read_bytes())
    switches=[x for x in spec['items'] if x.get('cell')=='PSSwitchCell']
    assert len(switches)==5
    assert {x['key'] for x in switches}=={'Enabled','ProviderMyMemory','ProviderGoogle','ProviderLibreTranslateAstian','ProviderLibreTranslateDE'}
    for name,size in [('JBSTIcon-v2.png',29),('JBSTIcon-v2@2x.png',58),('JBSTIcon-v2@3x.png',87)]:
        assert (bundle/name).read_bytes()==(root/'Library/PreferenceLoader/Preferences'/name).read_bytes()
        data=(bundle/name).read_bytes(); assert data[:8]==b'\x89PNG\r\n\x1a\n' and int.from_bytes(data[16:20],'big')==size and int.from_bytes(data[20:24],'big')==size
    assert not list(root.rglob('Preferences.framework'))
with tempfile.TemporaryDirectory() as td:
    td=Path(td); run('dpkg-deb','-R',packages[0],td)
    root=td/'var/jb' if scheme=='rootless' else td
    lib=root/'Library/MobileSubstrate/DynamicLibraries/JiboSileoTranslate.dylib'; assert lib.is_file()
    verify(root); run('/usr/bin/codesign','--verify','--strict','--all-architectures','--verbose=2',lib)
    before={str(p.relative_to(td)):hashlib.sha256(p.read_bytes()).hexdigest() for p in td.rglob('*') if p.is_file()}
    run('dpkg-deb','--root-owner-group','-Zgzip','-b',td,out)
    with tempfile.TemporaryDirectory() as vd:
        vd=Path(vd); run('dpkg-deb','-R',out,vd); after={str(p.relative_to(vd)):hashlib.sha256(p.read_bytes()).hexdigest() for p in vd.rglob('*') if p.is_file()}; assert before==after
        root=vd/'var/jb' if scheme=='rootless' else vd; verify(root)
        lib=root/'Library/MobileSubstrate/DynamicLibraries/JiboSileoTranslate.dylib'; run('/usr/bin/codesign','--verify','--strict','--all-architectures','--verbose=2',lib)
        assert set(run('xcrun','lipo','-archs',lib).split())=={'arm64','arm64e'}
        cmds=run('xcrun','otool','-l',lib); mins=re.findall(r'^\s*minos\s+(\S+)\s*$',cmds,re.M); assert len(mins)==2 and all(m.startswith('15.0') for m in mins)
        assert re.findall(r'^\s*platform\s+(\S+)\s*$',cmds,re.M)==['2','2']
    assert run('dpkg-deb','-f',out,'Architecture').strip()==({'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}[scheme])
    assert run('dpkg-deb','-f',out,'Version').strip()=='0.1.0-beta3'
    assert run('dpkg-deb','-f',out,'Package').strip()=='com.jiboteng.sileotranslate'
    assert run('dpkg-deb','-f',out,'Name').strip()=='季伯 sileo 翻译'
report={'scheme':scheme,'sha256':hashlib.sha256(out.read_bytes()).hexdigest(),'bytes':out.stat().st_size,'min_ios':'15.0','target_upper_ios':'17.3.1','apple_strict_signature':True,'device_tested':False,'runtime_compatibility_proven':False}
out.with_suffix('.verification.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n'); print(json.dumps(report,ensure_ascii=False))
