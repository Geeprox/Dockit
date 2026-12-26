"""Measure visible changes in video frames. Usage: python3 Checks/study_motion.py CLIP.mp4 > stats.csv
Requires NumPy and FFmpeg. Each row compares a frame with the immediately preceding one.
The optional raw RGB cache speeds up closer local study. Do not distribute it with reports.
"""
from pathlib import Path
import subprocess, sys, csv, argparse
import numpy as np

def measure(movie, cache):
    w,h=map(int,subprocess.check_output(
        ['ffprobe','-v','error','-select_streams','v:0','-show_entries','stream=width,height','-of','csv=p=0',movie]
        ).split(b','))
    width=320
    height=round(width*h/w)
    args=['ffmpeg','-v','error','-threads','3','-i',movie,'-an','-vf',f'scale={width}:{height}:flags=area',
          '-fps_mode','passthrough','-pix_fmt','rgb24','-f','rawvideo','pipe:1']
    writer=csv.writer(sys.stdout)
    writer.writerow(['frame','delta','changed_pct','colorful_pct','light','x','y'])
    with subprocess.Popen(args,stdout=subprocess.PIPE) as proc:
        before=None
        count=0
        while buf:=proc.stdout.read(width*height*3):
            if cache:
                cache.write(buf)
            rgb=np.frombuffer(buf,dtype=np.uint8).reshape(height,width,3).astype(np.int16)
            r,g,b=rgb.transpose(2,0,1)
            chroma=np.maximum(np.maximum(r,g),b)-np.minimum(np.minimum(r,g),b)
            diff=np.abs(rgb-(rgb if before is None else before))
            m=(diff[:,:,0]>=12)|(diff[:,:,1]>=12)|(diff[:,:,2]>=12)
            if m.any():
                y,x=(float(v.mean()) for v in np.where(m))
            else:
                x=y=0.
            writer.writerow([count,*(round(v,4) for v in (diff.mean(),m.mean()*100,(chroma>=64).mean()*100,
                                                      (.2126*r+.7152*g+.0722*b).mean(),x/width,y/height))])
            before=rgb
            count+=1
        if proc.wait():
            raise RuntimeError('video decoding failed')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('video',type=Path)
    parser.add_argument('--cache',type=argparse.FileType('wb'))
    args=parser.parse_args()
    measure(args.video,args.cache)
