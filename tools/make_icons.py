#!/usr/bin/env python3
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the launcher icons and the transparent logo.

usage, from the top folder: tools/make_icons.py logo.png preview.png
Needs NumPy, SciPy and Pillow.
"""
import numpy as np, sys, os
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage as nd
src=sys.argv[1]  # the logo on a white background
a=np.asarray(Image.open(src).convert('RGB')).astype(float)
light=a.min(axis=2)>110
lab,_=nd.label(light); bg=np.isin(lab,[lab[0,0],lab[0,-1],lab[-1,0],lab[-1,-1]])
inside=nd.binary_fill_holes(~bg)
core=nd.binary_erosion(inside,iterations=4)          # free of white fringe
idx=nd.distance_transform_edt(~core,return_distances=False,return_indices=True)
rgb=a[idx[0],idx[1]]
alpha=nd.gaussian_filter(nd.binary_erosion(inside,iterations=1).astype(float),0.8)
out=Image.fromarray(np.dstack([rgb,alpha*255]).round().astype(np.uint8),'RGBA')
ys,xs=np.where(inside); box=(xs.min(),ys.min(),xs.max()+1,ys.max()+1); print(box); out=out.crop(box)
side=max(out.size); sq=Image.new('RGBA',(side,side)); sq.paste(out,((side-out.width)//2,(side-out.height)//2))
sq.resize((512,512),Image.LANCZOS).save('app/assets/brand/logo.png')
# rgb without transparency goes on beyond the edge: the background layer
h,w=a.shape[:2]; pad=int(w*0.3); y,x=np.mgrid[-pad:h+pad,-pad:w+pad]
# The bevel at the edge would become a frame, so take the colours inside it
deep=nd.distance_transform_edt(np.pad(inside,1))[1:-1,1:-1]>w*0.03
jdx=nd.distance_transform_edt(~deep,return_distances=False,return_indices=True)
rgb=a[jdx[0],jdx[1]]
fill=rgb[np.clip(y,0,h-1),np.clip(x,0,w-1)]
b=nd.gaussian_filter(fill,(25,25,0)); full=Image.fromarray(np.clip(b,0,255).astype(np.uint8))
res='app/android/app/src/main/res/'
cx,cy=(box[0]+box[2])/2+pad,(box[1]+box[3])/2+pad
for d,k in (('mdpi',1),('hdpi',1.5),('xhdpi',2),('xxhdpi',3),('xxxhdpi',4)):
    n=int(48*k); sq.resize((n,n),Image.LANCZOS).save(f'{res}mipmap-{d}/ic_launcher.png')
    n=int(108*k); logo=int(72*k)
    f=Image.new('RGBA',(n,n)); f.paste(sq.resize((logo,logo),Image.LANCZOS),((n-logo)//2,)*2); f.save(f'{res}mipmap-{d}/ic_launcher_foreground.png')
    half=side*108/72/2; g=full.crop((int(cx-half),int(cy-half),int(cx+half),int(cy+half))).resize((n,n),Image.LANCZOS); g.save(f'{res}mipmap-{d}/ic_launcher_background.png')
    if k==4: fg,bk=f,g.convert('RGBA')
# preview: masks as launchers apply them
icon=Image.alpha_composite(bk,fg).crop((72,72,360,360)); pv=Image.new('RGB',(1240,330),(200,120,60))
t=sq.resize((288,288),Image.LANCZOS); pv.paste(t,(10,20),t)
for i,r in enumerate((144,80,20)):
    m=Image.new('L',(288*4,)*2); ImageDraw.Draw(m).rounded_rectangle((0,0,1151,1151),r*4,fill=255); pv.paste(icon,(320+300*i,20),m.resize((288,288),Image.LANCZOS))
pv.save(sys.argv[2])
