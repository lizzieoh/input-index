"""Sample across the clip, without decoding a long movie end to end."""
from pathlib import Path
import subprocess,os,tempfile,math
def sample(source,folder,key):
    tools=Path(__file__).resolve().parent/'Runtime/bin'
    def tool(name):return str(tools/name) if tools.is_dir() else name
    try:
        length=float(subprocess.check_output([tool('ffprobe'),'-v','error','-protocol_whitelist','file',
             '-show_entries','format=duration','-of','csv=p=0',str(source)],timeout=8,stderr=subprocess.DEVNULL))
        if not math.isfinite(length) or length<=0:return
        with tempfile.TemporaryDirectory(dir=folder) as scratch:
            for n in range(1,6):
                target=Path(scratch)/f'{n}.jpg'
                command=[tool('ffmpeg'),'-nostdin','-loglevel','error','-protocol_whitelist','file',
                         '-ss',str(length*n/6),'-i',str(source),'-frames:v','1',
                         '-vf','scale=336:336:force_original_aspect_ratio=decrease',str(target)]
                subprocess.run(command,check=True,timeout=10,capture_output=True)
                if target.exists():os.replace(target,folder/(key+'.'+target.name))
    except (OSError,ValueError,subprocess.SubprocessError):return
