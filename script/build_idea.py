"""Compile only against the public IntelliJ API. No IDE binaries ship with the plugin."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

root = Path(__file__).resolve().parents[1]
base = root / 'Extensions/IntelliJ'
release = '243.21565.193'
pins = {
    "core-ui": "4f5d6c1e8d730125133955e67ca104b51ab2665f7df7d31caa4ec9a30375fa7c",
    "core": "45fb33a981d3238f69a533b1a8b2bf7b6f9f5dbd7d396f5d0c5b8d43b771882d",
    "editor": "3c4c0417a1af778d4d7c81d5a299563b73853e104025859631792a83e354d327",
    "extensions": "524a332517825df17b84e199bb1d5837a2b06daa8ae9801fb69ca471e711db69",
    "ide-core": "52bba23c59418ed8413d507a975a19c94ff9d729fb1d8c541eaf700ed116fbf0",
    "ide-util-io": "7ed3387d51b7a45444da7cdeca41c5f20f4ea1eff04072754dd4d6f18d30b038",
    "ide": "23b7c5a31dc52bb9ac95815b44233872a6ef39e3da938f11c872c3eea2cfc2b7",
    "lang": "11501152cde1331c551271bd421a399ce6a6261e92bba242f80c4f58408cac83",
    "project-model": "6a012e4ef03e1776358f41c75282ea989cb486e6671558dc97838395b4a056ac",
    "util-base": "60450a50baec51a97aaef28ed6120bd0cca378b3cd099f4878bfc11ca610565e",
    "util": "560e8ae77ff91c076e81df0c91ee6cdcc9cac6f4335cfcba9733da662f8b8395"
}
cache = root / '.build/idea-api' / release
cache.mkdir(parents=True, exist_ok=True)
for artifact, expected in pins.items():
    file = cache / (artifact + '.jar')
    if not file.exists():
        path = f'com/jetbrains/intellij/platform/{artifact}/{release}/{artifact}-{release}.jar'
        # The second origin is the CDN used by the JetBrains repository for this
        # release. Both downloads must match the same checked-in digest.
        origins = ('https://www.jetbrains.com/intellij-repository/releases/',
                   'https://d2cico3c979uwg.cloudfront.net/')
        with tempfile.TemporaryDirectory(dir=cache) as folder:
            download = Path(folder) / 'download.jar'
            for origin in origins:
                status = subprocess.run(['curl', '-fsSL', '--proto', '=https', '--retry', '2',
                                         '--connect-timeout', '12', '--max-time', '90',
                                         '-o', download, origin + path])
                if status.returncode == 0:
                    if hashlib.sha256(download.read_bytes()).hexdigest() != expected:
                        raise RuntimeError('IntelliJ API checksum mismatch for ' + artifact)
                    download.replace(file)
                    break
            else:
                raise RuntimeError('Unable to download the pinned IntelliJ API for ' + artifact)
    if hashlib.sha256(file.read_bytes()).hexdigest() != expected:
        raise RuntimeError('IntelliJ API checksum mismatch for ' + artifact)
compiler = ['javac', '--release', '17']
if os.getenv('DOCKIT_ECJ'):
    compiler = ['java', '-jar', os.environ['DOCKIT_ECJ'], '-17']
with tempfile.TemporaryDirectory() as tmp:
    classes = Path(tmp) / 'classes'
    classes.mkdir()
    cp = os.pathsep.join(str(cache / (k + '.jar')) for k in pins)
    subprocess.run([*compiler, '-proc:none', '-cp', cp, '-d', classes,
                    *sorted((base / 'src').rglob('*.java')), root / 'Checks/BuildStateCheck.java'], check=True)
    subprocess.run(['java', '-Duser.home=' + tmp, '-cp', classes, 'app.dockit.idea.BuildStateCheck'], check=True)
    jar = Path(tmp) / 'dockit-idea.jar'
    with zipfile.ZipFile(jar, 'w', zipfile.ZIP_DEFLATED) as archive:
        archive.write(base / 'resources/META-INF/plugin.xml', 'META-INF/plugin.xml')
        for entry in sorted(classes.rglob('*.class')):
            if entry.name != 'BuildStateCheck.class':
                archive.write(entry, entry.relative_to(classes))
    output = root / 'dist/Dockit-IntelliJ.zip'
    output.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(output, 'w', zipfile.ZIP_DEFLATED) as plugin:
        plugin.write(jar, 'Dockit-IntelliJ/lib/dockit-idea.jar')
    print(output)
