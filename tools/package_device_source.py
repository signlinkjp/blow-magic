#!/usr/bin/env python3
"""Archive committed source plus verified build-generated WAVs, never credentials/build caches."""
import hashlib, io, pathlib, subprocess, sys, zipfile
root=pathlib.Path(__file__).resolve().parents[1]
out=pathlib.Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
sha=subprocess.check_output(["git","rev-parse","HEAD"],cwd=root,text=True).strip()
archive=out/"BLOW-MAGIC-No018-source.zip"
raw=subprocess.check_output(["git","archive","--format=zip","HEAD"],cwd=root)
with zipfile.ZipFile(io.BytesIO(raw)) as original,zipfile.ZipFile(archive,"w",compression=zipfile.ZIP_DEFLATED) as z:
    for info in original.infolist():
        z.writestr(info,original.read(info.filename))
    for directory in ("ios/BlowMagic/audio","android/app/src/main/res/raw"):
        files=sorted((root/directory).glob("*.wav"))
        assert len(files)==15,(directory,len(files))
        for f in files:
            name=f.relative_to(root).as_posix()
            if name not in z.namelist():z.write(f,name)
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    for folder in ("ios/BlowMagic/audio/","android/app/src/main/res/raw/"):
        assert sum(n.startswith(folder) and n.endswith(".wav") for n in z.namelist())==15
(out/"commit.txt").write_text(sha+"\n")
(out/"SHA256SUMS.txt").write_text(hashlib.sha256(archive.read_bytes()).hexdigest()+"  "+archive.name+"\n")
print("Source handoff verified",sha,archive.stat().st_size)
