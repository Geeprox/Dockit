"""Exercise the compiled host with an isolated HOME and a single mock Chrome connection."""
import tempfile, subprocess, struct, os, json, pathlib
root=pathlib.Path(__file__).resolve().parents[1]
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
    body=(browser/'state.json').read_text()
    (browser/'focus.json').write_text(body)
    assert poll([dict(tab,active=True)])=={'focus':37,'title':'Review needed'}
    (browser/'focus.json').write_text(body)
    assert poll([dict(tab,title='Changed')])=={}
    host.stdin.close()
    assert host.wait(5)==0
    print('PASS native messaging, title revalidation and one-time focus delivery')
