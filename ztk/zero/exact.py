# exact.py: the charts around Annapolis as tiles, with the exact colors of tile57
import subprocess,math,os,sys,collections
import numpy as np
import concurrent.futures as f
from PIL import Image
Image.MAX_IMAGE_PIXELS=None
S=sys.argv[1]; lon,lat=-76.4600,38.9680
size={0:{11:(12,10),12:(18,14),13:(22,16),14:(26,18),15:(28,20),16:(30,20),17:(32,22)},2:{11:(8,6),12:(12,8),13:(14,10),14:(16,12),15:(18,12),16:(18,12),17:(22,14)}}
name={0:'day',2:'night'}
def work(a):
    s,z=a; w,h=[v*256 for v in size[s][z]]; n=256*2**z
    x=(lon+180)/360*n; y=(1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n
    tx,ty=round((x-w/2)/256),round((y-h/2)/256); cx,cy=tx*256+w/2,ty*256+h/2
    b=f'big{s}_{z}.png'
    r=subprocess.run(['./dump',S+'/bk-base17',repr(cx/n*360-180),repr(math.degrees(math.atan(math.sinh(math.pi*(1-2*cy/n))))),str(z),str(w),str(h),str(s),'/dev/null',b],capture_output=True,text=True)
    im=np.asarray(Image.open(b).convert('RGB')).astype(np.uint32); v=im[...,0]<<16|im[...,1]<<8|im[...,2]
    u,inv,c=np.unique(v,return_inverse=True,return_counts=True); inv=inv.reshape(v.shape)
    top=np.argsort(-c)[:128]                       # the most used colors stay as they are
    rgb=lambda q: np.stack([q>>16&255,q>>8&255,q&255],-1).astype(np.int32)
    P=rgb(u[top]); U=rgb(u); near=np.empty(len(u),np.uint8)
    for i in range(0,len(u),4096): near[i:i+4096]=((U[i:i+4096,None]-P[None])**2).sum(-1).argmin(1)
    out=near[inv]; ex=np.isin(np.arange(len(u)),top[:60])
    assert (u[top][near[ex]]==u[ex]).all()         # the proof: each main color is the same after
    d=f'pack/charts/{name[s]}/{z}'; os.makedirs(d,exist_ok=True); t=0
    for j in range(h//256):
        for i in range(w//256):
            p=Image.fromarray(out[j*256:j*256+256,i*256:i*256+256],'P'); p.putpalette([int(k) for q in P for k in q]+[0]*(768-3*len(P)))
            q=f'{d}/{tx+i}_{ty+j}.png'; p.save(q,optimize=True); t+=os.path.getsize(q)
    os.remove(b)
    return f"{name[s]} {z} {r.stdout[:4]} {t/1e6:.1f} MB, {100*c[top].sum()/c.sum():.2f}% of the points exact, first {['#%06x'%k for k in u[top][:5]]}"
if __name__=='__main__':
    with f.ProcessPoolExecutor(3) as e:
        for r in e.map(work,[(s,z) for s in size for z in size[s]]): print(r,flush=True)
