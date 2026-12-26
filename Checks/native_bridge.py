"""Exercise the compiled host with an isolated HOME and a single mock Chrome connection."""
import uuid, base64, hashlib, tempfile, subprocess, struct, os, json, pathlib
root=pathlib.Path(__file__).resolve().parents[1]
manifest=json.loads((root/'Extensions/Chrome/manifest.json').read_text())
extension=hashlib.sha256(base64.b64decode(manifest['key'])).hexdigest()[:32].translate(str.maketrans('0123456789abcdef','abcdefghijklmnop'))
assert extension in (root/'Sources/Dockit/Connectors.swift').read_text()
assert set(manifest['permissions'])=={'nativeMessaging','activeTab','storage'} and 'host_permissions' not in manifest
assert manifest['optional_permissions']==['tabs'] and 'content_scripts' not in manifest
assert 'optional_host_permissions' not in manifest
for asset in ['manifest.json','popup.js','worker.js','popup.css','popup.html']:
    assert asset in (root/'Sources/Dockit/Connectors.swift').read_text()
with tempfile.TemporaryDirectory() as scratch:
    env={**os.environ,'HOME':scratch,'CFFIXED_USER_HOME':scratch}
    host=subprocess.Popen([root/'.build/debug/DockitTabs'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,env=env)
    tab={'id':37,'title':'Review needed'}
    def poll(items):
        raw=json.dumps(items).encode()
        host.stdin.write(struct.pack('<I',len(raw))+raw)
        host.stdin.flush()
        size=struct.unpack('<I',host.stdout.read(4))[0]
        return json.loads(host.stdout.read(size))
    assert poll([tab])=={}
    browser=pathlib.Path(scratch)/'Library/Application Support/Dockit/Browser'
    ticket=str(uuid.uuid4()).upper()
    snapshot=json.loads((browser/'state.json').read_text())
    body=json.dumps(dict(snapshot,request=ticket))
    (browser/'focus.json').write_text(json.dumps(dict(snapshot,connection=str(uuid.uuid4()),request=ticket)))
    assert poll([tab])=={}
    (browser/'focus.json').write_text(body)
    assert poll([dict(tab,active=True)])=={'focus':37,'title':'Review needed','ticket':ticket}
    raw=json.dumps(dict(ticket=ticket,ok=True)).encode()
    host.stdin.write(struct.pack('<I',len(raw))+raw)
    assert poll([tab])=={}
    assert json.loads((browser/'receipt.json').read_text())==dict(ticket=ticket,ok=True)
    (browser/'focus.json').write_text(body)
    assert poll([dict(tab,title='Changed')])=={}
    host.stdin.close()
    assert host.wait(5)==0
    print('PASS native messaging, title revalidation and one-time focus delivery')
