# XC95144XL .jed -> equations, from Project Combine's documentation + database text. usage: python -I xcdec.py db.txt file.jed pins.txt [names...]
import sys,re
db,jed,pinf=sys.argv[1:4]
# --- database: CHIP2 (xc95144xl) IMUX, BOND9 (tq100)
T=open(db).read().split('\n')
def block(h):
    i=next(k for k,l in enumerate(T) if l.startswith(h)); j=next(k for k in range(i,len(T)) if T[k]=='}'); return T[i:j]
imux={};cur=None
for l in block('chip CHIP2'):
    m=re.match(r'\s*IM\[(\d+)\]\.MUX: (.*)',l)
    if m: cur=int(m[1]);imux[cur]=([tuple(map(int,re.findall(r'F(\d+)\.B(\d+)',b)[0])) for b in m[2].split()],{});continue
    m=re.match(r'\s*([01]+): (\S+)',l)
    if m and cur is not None: imux[cur][1][m[1]]=m[2]
io2pin={}
for l in block('bond BOND9'):
    m=re.match(r'\s*pin P(\d+) = IOB_C0B(\d+)MC(\d+)',l)
    if m: io2pin[(int(m[2]),int(m[3]))]=int(m[1])
name={}
for l in open(pinf):
    p=l.split()
    if len(p)>1: name[int(p[0])]=p[1]
# --- jed
s=open(jed,'rb').read().decode('latin1')
qf=int(re.search(r'QF(\d+)\*',s)[1]); F=bytearray(qf); seen=0
for a,b in re.findall(r'(?:^|\n|\*)L(\d+)\s([01\s]+)\*',s):
    b=re.sub(r'\s','',b);a=int(a)
    for k,c in enumerate(b): F[a+k]=c=='1'
    seen+=len(b)
ck=sum(sum(F[i+k]<<k for k in range(8) if i+k<qf) for i in range(0,qf,8))&0xffff
print('# fuses',qf,'given',seen,'set',sum(F),'checksum calc %04X file %s'%(ck,re.search(r'\*\s*C([0-9A-F]{4})\*',s)[1]))
N=8;RB=108*N
def bit(fb,row,col,b):
    return F[row*RB+(col*8*N+fb*8+b if col<9 else 72*N+(col-9)*6*N+fb*6+b)]
def hi(fb,row,b): return bit(fb,row,b%9,6+b//9)
def mcb(fb,mc,row): return bit(fb,row,mc%9,6+mc//9)
def nm(sig):
    k,b,m=re.match(r'(IOB|MC)_C0B(\d+)MC(\d+)',sig).groups();b=int(b);m=int(m);p=io2pin.get((b,m))
    if k=='IOB': return name.get(p,'P%s'%p)
    return mcn(b,m)
def mcn(b,m):
    p=io2pin.get((b,m))
    if p and isout(b,m): return name.get(p,'P%d'%p)+'.o'
    return 'q%d_%d'%(b,m)
def isout(b,m): return mcb(b,m,30) or mcb(b,m,15)*2+mcb(b,m,14)==3 or any(mcb(b,m,r) for r in(27,28,29))
IM=[[None]*54 for _ in range(N)]
bad=0
for fb in range(N):
    for j,(bits,vals) in imux.items():
        v=''.join(str(hi(fb,r,b)) for r,b in bits); IM[fb][j]=vals.get(v)
        if v not in vals: bad+=1
        # no other mux bit of this input may be set
print('# mux codes not in the database:',bad)
badpt=0
def pt(fb,m,k):
    global badpt
    out=[];c=k+(m%3)*5;b=m//3
    for l in range(54):
        n,p=bit(fb,2*l,c,b),bit(fb,2*l+1,c,b)
        if n or p:
            s=IM[fb][l]
            if s in(None,'NONE'): badpt+=1;s='??';out.append(s);continue
            if p: out.append(nm(s))
            if n: out.append('/'+nm(s))
    return ' & '.join(sorted(out,key=lambda x:x.strip('/'))) or '1'
AL=['-','SUM','EXPORT','SPECIAL']
def alloc(fb,m,k): return AL[mcb(fb,m,13+2*k)*2+mcb(fb,m,12+2*k)]
def exports(fb,m,d,depth=0):
    r=[pt(fb,m,k) for k in range(5) if alloc(fb,m,k)=='EXPORT']
    if depth<17:
        if not mcb(fb,m,23) and not mcb(fb,(m-1)%18,25) and hasx(fb,(m-1)%18): r+=exports(fb,(m-1)%18,'U',depth+1)
        if not mcb(fb,m,24) and mcb(fb,(m+1)%18,25): r+=exports(fb,(m+1)%18,'D',depth+1)
    return r
def hasx(fb,m): return True
def lp(fb,m,k): return '' if mcb(fb,m,45+k) else ' [LP]'
sel=set(sys.argv[4:])
for fb in range(N):
    if not hi(fb,78,0): continue
    for m in range(18):
        used=any(alloc(fb,m,k)!='-' for k in range(5)) or isout(fb,m) or mcb(fb,m,22)
        if not used: continue
        n=mcn(fb,m)
        if sel and n not in sel and n.replace('.o','') not in sel: continue
        S=[pt(fb,m,k)+lp(fb,m,k) for k in range(5) if alloc(fb,m,k)=='SUM']
        if mcb(fb,m,23): S+=[x+' {up}' for x in exports(fb,(m-1)%18,'U')]
        if mcb(fb,m,24): S+=[x+' {dn}' for x in exports(fb,(m+1)%18,'D')]
        comb=mcb(fb,m,32)
        if not S and not isout(fb,m) and all(alloc(fb,m,k) in('-','EXPORT') for k in range(5)): continue
        print('\n%s  [FB%d MC%d pin %s] %s%s%s'%(n,fb+1,m+1,io2pin.get((fb,m),'-'),'comb' if comb else ('TFF' if mcb(fb,m,39) else 'DFF')+' init%d'%mcb(fb,m,42),'' if mcb(fb,m,26) else ' sumLP',' fast' if mcb(fb,m,44) else ' slow'))
        print('   %s = %s('%(n if comb else 'D','/' if mcb(fb,m,22) else ''))
        for x in S: print('        | '+x)
        print('      )'+(' xor ('+pt(fb,m,4)+')' if alloc(fb,m,4)=='SPECIAL' else ''))
        if not comb:
            cm=mcb(fb,m,34)*2+mcb(fb,m,33)
            print('   clk = %s%s'%('/' if mcb(fb,m,35) else '',[name.get(23),name.get(27),name.get(22),'PT('+pt(fb,m,0)+')'][cm]))
            ce=mcb(fb,m,37)*2+mcb(fb,m,36)
            if ce: print('   ce  = '+pt(fb,m,1+ce))
            print('   rst = '+('FSR' if mcb(fb,m,40) else pt(fb,m,2) if alloc(fb,m,2)=='SPECIAL' and ce!=1 else '0')+'  set = '+('FSR' if mcb(fb,m,41) else pt(fb,m,3) if alloc(fb,m,3)=='SPECIAL' and ce!=2 else '0'))
        if io2pin.get((fb,m)):
            om=mcb(fb,m,29)*4+mcb(fb,m,28)*2+mcb(fb,m,27);inv=mcb(fb,m,30)
            print('   oe  = %s%s'%('/' if inv and (om or alloc(fb,m,1)=='SPECIAL') else '', 'FOE%d'%(om>>1) if om else (pt(fb,m,1) if alloc(fb,m,1)=='SPECIAL' else ('1' if inv else '0 (input only)'))))
print('\n# PT inputs with no mux source:',badpt)
print('# globals: FSR_INV %d FCLK %d%d%d FOE %d%d%d%d term %s'%(tuple(bit(0,2,b%9,6+b//9) for b in range(8))+(('FLOAT' if bit(0,2,8,6) else 'KEEPER'),)))
print('# clocked by GCK:', {p:name.get(p) for p in(22,23,27)})
