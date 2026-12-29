# Reads the log of a "-d --profiling ... --step-bench=N" run: python3 -I tools/step_profile.py LOG [ROWS]
import re,sys,collections as C
S=C.defaultdict(float);T=C.defaultdict(float);N=C.defaultdict(float);fr=0;on=False
lines=open(sys.argv[1],errors='replace').read().split('\n');k=None;tot=0
for l in lines:
    if '[step] start' in l: on=True
    if '[step] stop' in l: on=False
    if not on: continue
    if l.startswith('FRAME'): fr+=1;continue
    m=re.match(r'\d+:(.*)',l)
    if m: k=m.group(1);continue
    m=re.search(r'total: ([\d.e-]+)/.*self: ([\d.e-]+)/.*tcalls: (\d+)',l)
    if m and k: S[k]+=float(m[2]);T[k]+=float(m[1]);N[k]+=int(m[3]);k=None
f=max(fr,1);n=int(sys.argv[2]) if len(sys.argv)>2 else 45
def sh(k): p=k.split('::');return p[0].split('/')[-1]+':'+'::'.join(p[1:])
print('frames',fr,'self sum ms %.1f'%(sum(S.values())/f*1e3))
print('--self');[print('%6.2f self %6.2f tot %7.0f calls %s'%(S[k]/f*1e3,T[k]/f*1e3,N[k]/f,sh(k))) for k in sorted(S,key=S.get,reverse=True)[:n]]
print('--total');[print('%6.2f tot %6.2f self %7.0f calls %s'%(T[k]/f*1e3,S[k]/f*1e3,N[k]/f,sh(k))) for k in sorted(S,key=T.get,reverse=True)[:n+25]]
F=C.defaultdict(float)
for k in S:F[k.split('::')[0].split('/')[-1]]+=S[k]/f*1e3
print('--file');print(', '.join('%s %.2f'%(a,b) for a,b in sorted(F.items(),key=lambda x:-x[1])[:25]))
