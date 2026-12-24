import re,json,sys
t=open(sys.argv[1],errors='ignore').read().splitlines()
out=[];full={0:0,1:0};minute='0'
for l in t:
    m=re.match(r'\[soak\] min (\d+)',l)
    if m:
        minute=m.group(1)
        for a,b in re.findall(r'T(\d) store (\d+)',l): full[int(a)]=max(full.get(int(a),0),int(b))
        if int(minute)%10==0: out.append('m%s '%minute+' '.join(re.findall(r'T\d store \d+',l)))
    m=re.search(r'\{"?.*\}',l) if l.startswith('[fight]') else None
    if m:
        try: e=json.loads(m.group(0))
        except Exception: continue
        n=e.get('event')
        if n in('warhead_bought','warhead_doors','warhead_away','warhead_dud','antimatter_blast','ship_destroyed','team_out','match_end','raid_goes_in') or str(n).startswith('core_'):
            if n=='ship_destroyed' and minute<'0': continue
            out.append('%s m%.1f %s'%(n,e.get('t',0)/60,' '.join('%s=%s'%(k,v) for k,v in e.items() if k in('ship','team','at','killed','shields','reach','winner','by','on'))))
    if l.startswith('[share]'): out.append('store'+l[7:]+' warhead?')
    if l.startswith('[match]') or 'SCRIPT ERROR' in l: out.append(l[:200])
out.append('last minute %s, most in store %s, print notes: %d warhead'%(minute,full,sum('a warhead for' in l for l in t)))
w=[o for o in out if 'warhead' in o or 'antimatter' in o or 'last minute' in o]
def note(title,ls):
    s='%0A'.join(ls)
    for i in range(0,min(len(s),12000),3800): print('::notice title=%s %d::%s'%(title,i//3800,s[i:i+3800]))
note('warheads',w); note('match',[o for o in out if o not in w][-160:])
