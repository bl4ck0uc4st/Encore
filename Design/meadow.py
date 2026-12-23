"""The night meadow in front of the player: hills, pines, string lights and the people watching.

Everything is drawn from numbers, so it can be made as large as needed.
"""
import math, random
W,H=1600,560
def f(v): return f'{v:.1f}'
def smooth(pts):
    """A soft line through the points."""
    d=f'M{f(pts[0][0])} {f(pts[0][1])}'
    for i in range(len(pts)-1):
        p0=pts[i-1] if i else pts[i]; p1,p2=pts[i],pts[i+1]; p3=pts[i+2] if i+2<len(pts) else p2
        d+=f'C{f(p1[0]+(p2[0]-p0[0])/6)} {f(p1[1]+(p2[1]-p0[1])/6)} {f(p2[0]-(p3[0]-p1[0])/6)} {f(p2[1]-(p3[1]-p1[1])/6)} {f(p2[0])} {f(p2[1])}'
    return d
def hill(pts,fill): return f'<path d="{smooth(pts)}L{W+20} {H+10}L-20 {H+10}Z" fill="{fill}"/>'
def pine(x,base,h,seed,dark,lit,spread=.205):
    """A slim fir: tiers of drooping branches, the side to the moon a little lighter."""
    r=random.Random(seed); n=max(7,int(h/26)); out=''
    left=[]; right=[]
    for i in range(n+1):
        t=i/n; y=base-h+h*.965*t; w=h*spread*(t**.86)*(.93+.14*r.random())
        if i==0: left.append((x,y)); right.append((x,y)); continue
        droop=h*.030*(.7+.6*r.random())
        left+=[(x-w,y+droop),(x-w*.44,y-h*.006)]; right+=[(x+w*(.92+.16*r.random()),y+droop),(x+w*.44,y-h*.006)]
    j=lambda p:'L'.join(f'{f(a)} {f(b)}' for a,b in p)
    out+=f'<path d="M{f(x-h*.012)} {f(base-h*.06)}h{f(h*.024)}v{f(h*.075)}h{f(-h*.024)}z" fill="{dark}"/>'
    out+=f'<path d="M{j(left)}L{j(right[::-1])}Z" fill="{dark}" stroke="{dark}" stroke-width="1.6" stroke-linejoin="round"/>'
    side=right if x<W/2 else left; s=1 if x<W/2 else -1; inner=[]
    for i in range(1,n+1):
        t=i/n; y=base-h+h*.965*t; w=h*spread*(t**.86)
        inner+=[(x+s*w*.50,y+h*.012),(x+s*w*.10,y-h*.02)]
    out+=f'<path d="M{j(side)}L{j(inner[::-1])}Z" fill="{lit}" stroke="{lit}" stroke-width="1" stroke-linejoin="round" opacity=".8"/>'
    return out
def lights(a,b,sag,n,seed):
    r=random.Random(seed); q=lambda t:(a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t+sag*4*t*(1-t))
    pts=[q(i/24) for i in range(25)]; out=f'<path d="{smooth(pts)}" fill="none" stroke="#150c2c" stroke-width="1.7"/>'
    for i in range(1,n):
        x,y=q(i/n); g=6.4+r.random()*1.2
        out+=f'<circle cx="{f(x)}" cy="{f(y+5)}" r="{f(g*3.6)}" fill="url(#glow)"/><circle cx="{f(x)}" cy="{f(y+5)}" r="3.5" fill="#FFE6B4"/>'
    return out
BODY={'sit':'M-27 7C-29-6-24-17-19.500-27C-17-33-11-36-6.500-37.500C-5-38.500-4.600-41-4.600-44H4.600C4.600-41 5-38.500 6.500-37.500C11-36 17-33 19.500-27C24-17 29-6 27 7Z',
      'back':'M-24 7C-25-6-22-17-19-27C-17-33-11-36-6.500-37.500C-5-38.500-4.600-41-4.600-44H4.600C4.600-41 5-38.500 6.500-37.500C11-36 17-33 20-27C24-19 29-10 34 1C35 4 31 6 29 3L20.500-10C21-4 21 2 20 7Z',
      'knees':'M-31 7C-32-3-27-9-22-14C-21-22-18-31-6.500-37.500C-5-38.500-4.600-41-4.600-44H4.600C4.600-41 5-38.500 6.500-37.500C18-31 21-22 22-14C27-9 32-3 31 7Z'}
HEAD={'short':'M-9.600-53C-10.400-64.500-5-69 0-69S10.400-64.500 9.600-53C9-46.500 5-42.500 0-42.500S-9-46.500-9.600-53Z',
      'long':'M-10.800-50C-12.500-65-6-69.500 0-69.500S12.500-65 10.800-50C11-41 13-35 12-26C6-23-6-23-12-26C-13-35-11-41-10.800-50Z',
      'bun':'M-9.600-53C-10.300-63.500-6-67.800-3.600-68.500C-6.600-72-4-77.500 0-77.500S6.600-72 3.600-68.500C6-67.800 10.300-63.500 9.600-53C9-46.500 5-42.500 0-42.500S-9-46.500-9.600-53Z',
      'beanie':'M-10.600-55C-11.600-64-7.500-68.600-2.400-69.700C-4-73.500-1.800-75.500 0-75.500S4-73.500 2.400-69.700C7.500-68.600 11.600-64 10.600-55C10.200-46.500 5-42.500 0-42.500S-10.200-46.500-10.600-55Z',
      'curls':'M-9-49C-14-51-14.500-57-11.500-60C-12-66-7-69.500-3.500-69C-1-71.500 3.500-71 5-68.700C9.500-68.500 12.500-64 11.300-60C14.500-57 13.500-51 9-49C7.500-45 4-42.500 0-42.500S-7.500-45-9-49Z'}
def person(x,base,s,head,body,lean=0,flip=1,tone='url(#p1)'):
    """Somebody sitting in the grass, seen from behind. The warm copy behind peeks out by a hair: that is the light on them."""
    shape=f'<path d="{BODY[body]}"/><path d="{HEAD[head]}"/>'
    return (f'<g transform="translate({f(x)} {f(base)}) scale({s*flip:.3f} {s}) rotate({lean})"><g fill="url(#rim)" transform="translate(0 -1.500)">{shape}</g><g fill="{tone}">{shape}</g></g>')
def grass(y,n,seed,fill,hmin=6,hmax=15):
    r=random.Random(seed); d=''
    for _ in range(n):
        x=r.uniform(-10,W+10); h=r.uniform(hmin,hmax); l=r.uniform(-4,4); d+=f'M{f(x-1.6)} {f(y+r.uniform(-1,7))}q{f(l*.3)} {f(-h*.6)} {f(l)} {f(-h)}q{f(-l*.2+1.5)} {f(h*.5)} {f(3.2-l)} {f(h)}z'
    return f'<path d="{d}" fill="{fill}"/>'
def meadow():
    defs='''<defs><linearGradient id="h1" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#5B3A86"/><stop offset=".55" stop-color="#38235F"/></linearGradient>
<linearGradient id="h2" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#3D2769"/><stop offset=".6" stop-color="#231645"/></linearGradient>
<linearGradient id="h3" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#271A4B"/><stop offset=".5" stop-color="#160E30"/><stop offset="1" stop-color="#0F0A22"/></linearGradient>
<linearGradient id="h4" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#180F33"/><stop offset=".45" stop-color="#0E0920"/></linearGradient>
<radialGradient id="glow"><stop stop-color="#FFC070" stop-opacity=".62"/><stop offset=".35" stop-color="#FF9A50" stop-opacity=".2"/><stop offset="1" stop-color="#FF8A40" stop-opacity="0"/></radialGradient>
<radialGradient id="spill"><stop stop-color="#FF9E6E" stop-opacity=".34"/><stop offset=".5" stop-color="#FF8E7A" stop-opacity=".12"/><stop offset="1" stop-color="#FF9E6E" stop-opacity="0"/></radialGradient><linearGradient id="rim" gradientUnits="userSpaceOnUse" x1="0" y1="-76" x2="0" y2="2"><stop stop-color="#FFC39A"/><stop offset=".45" stop-color="#F0806E"/><stop offset="1" stop-color="#7A2F63" stop-opacity="0"/></linearGradient><linearGradient id="p1" gradientUnits="userSpaceOnUse" x1="0" y1="-76" x2="0" y2="8"><stop stop-color="#2B1744"/><stop offset="1" stop-color="#0E0920"/></linearGradient><linearGradient id="p2" gradientUnits="userSpaceOnUse" x1="0" y1="-76" x2="0" y2="8"><stop stop-color="#33204F"/><stop offset="1" stop-color="#160E30"/></linearGradient></defs>'''
    s=defs
    s+=hill([(-20,250),(150,206),(330,226),(520,262),(700,284),(880,280),(1080,246),(1270,204),(1450,214),(1620,252)],'url(#h1)')
    # far little firs on the first hill
    for i,(x,h) in enumerate([(300,44),(322,58),(346,48),(372,36),(1236,40),(1262,56),(1288,64),(1312,46),(1338,34)]): s+=pine(x,232 if x<800 else 214,h,40+i,'#2F1D55','#4A2F78',.23)
    s+=hill([(-20,300),(180,286),(380,300),(600,326),(800,334),(1000,324),(1210,294),(1420,280),(1620,300)],'url(#h2)')
    for i,(x,b,h) in enumerate([(232,306,112),(268,310,146),(306,314,104),(1298,300,108),(1336,300,150),(1374,300,118)]): s+=pine(x,b,h,60+i,'#1E1240','#33205F',.215)
    s+=lights((150,150),(420,322),30,9,3)+lights((1450,150),(1180,316),30,9,4)
    s+=hill([(-20,346),(260,340),(520,356),(800,362),(1080,354),(1340,338),(1620,344)],'url(#h3)')
    s+='<ellipse cx="800" cy="352" rx="640" ry="92" fill="url(#spill)"/>'+grass(362,240,5,'#1C1238',5,12)
    for i,(x,b,h) in enumerate([(26,372,300),(88,366,352),(150,362,262),(204,366,190),(1396,366,196),(1450,362,268),(1512,366,356),(1576,372,306)]): s+=pine(x,b,h,80+i,'#120A28','#271848',.2)
    s+=lights((-10,112),(96,150),26,5,7)+lights((92,150),(206,232),22,5,8)+lights((1610,112),(1506,150),26,5,9)+lights((1508,150),(1396,230),22,5,10)
    far=[(566,392,.62,'short','sit',0,1),(604,391,.6,'long','sit',3,1),(664,393,.62,'curls','knees',0,1),(724,392,.6,'short','back',0,1),(782,393,.61,'beanie','sit',0,1),(842,392,.6,'long','sit',4,1),(866,392,.62,'short','sit',-4,1),(934,393,.61,'bun','back',0,-1),(1000,392,.62,'short','knees',0,1),(1046,391,.6,'curls','sit',0,1)]
    for p in far: s+=person(*p,tone='url(#p2)')
    s+=grass(396,300,15,'#140C2B',4,10)
    near=[(424,436,1.06,'beanie','back',0,1),(500,433,1.02,'long','sit',5,1),(537,434,1.06,'short','sit',-5,1),(622,435,1.0,'curls','knees',0,1),(700,436,1.05,'short','back',0,-1),(786,435,.78,'bun','sit',0,1),(822,436,1.03,'long','sit',3,1),(905,435,1.04,'short','knees',0,1),(985,436,1.02,'beanie','sit',4,1),(1021,435,1.0,'curls','sit',-5,1),(1104,436,1.05,'short','back',0,1),(1180,434,1.02,'bun','sit',0,1)]
    for p in near: s+=person(*p)
    s+=hill([(-20,424),(300,432),(560,441),(800,445),(1040,441),(1300,432),(1620,424)],'url(#h4)')+grass(446,420,9,'#0F0922',7,17)
    return s
def svg(body, w=W, h=H):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {W} {H}">{body}</svg>'
