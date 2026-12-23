# -*- coding: utf-8 -*-
import re, sqlite3, os, glob, time, sys, io, json, gzip, shutil
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8')

SRC = r'd:\zhognyi\_source\utf8'
IDX = r'd:\zhognyi\tcm_app\assets\data\index.json'
_pre = open(r'd:\zhognyi\tcm_app\tool\measure2.py', encoding='utf-8').read().split("idx=json.load")[0]
_pre = '\n'.join(l for l in _pre.splitlines() if 'TextIOWrapper' not in l)
exec(_pre)

idx=json.load(open(IDX,encoding='utf-8'))
total_chars=sum(b['l'] for b in idx['books'])
files=sorted(glob.glob(os.path.join(SRC,'*.txt')))[:120]
sample_chars=0
parsed=[]
for fp in files:
    raw=open(fp,encoding='utf-8').read()
    text,secs=parse(raw,'')
    if not secs: continue
    parsed.append((int(os.path.basename(fp)[:-4]),text,secs))
    sample_chars+=len(text)
factor=total_chars/sample_chars
print(f'sample chars={sample_chars} factor={factor:.2f}')

WINDOW=5000; STEP=4900
def win_tokens(text):
    out=[]; run=[]
    def flush():
        if not run: return
        out.extend(run)
        for i in range(len(run)-1): out.append(run[i]+run[i+1])
        run.clear()
    for ch in text:
        if is_han(ch): run.append(ch)
        else: flush()
    flush()
    return ' '.join(out)

def build(path, with_uni=True):
    if os.path.exists(path): os.remove(path)
    c=sqlite3.connect(path)
    c.execute('PRAGMA journal_mode=OFF'); c.execute('PRAGMA synchronous=OFF'); c.execute('PRAGMA temp_store=MEMORY'); c.execute('PRAGMA cache_size=-200000')
    c.execute("CREATE VIRTUAL TABLE f USING fts5(tokens, tokenize='unicode61', content='', detail=none)")
    t0=time.time(); buf=[]; nwins=0
    for bid,text,secs in parsed:
        start=0; wi=0; L=len(text)
        while start<L:
            end=min(L,start+WINDOW)
            seg=text[start:end]
            if not with_uni:
                # bigram only: drop single chars
                toks=[]; run=[]
                def fl():
                    if run:
                        for i in range(len(run)-1): toks.append(run[i]+run[i+1])
                        run.clear()
                for ch in seg:
                    if is_han(ch): run.append(ch)
                    else: fl()
                fl(); tstr=' '.join(toks)
            else:
                tstr=win_tokens(seg)
            buf.append((bid*10000+wi,tstr)); nwins+=1
            if len(buf)>=1000:
                c.executemany('INSERT INTO f(rowid,tokens) VALUES(?,?)',buf); buf=[]
            if end>=L: break
            start += STEP; wi+=1
    if buf: c.executemany('INSERT INTO f(rowid,tokens) VALUES(?,?)',buf)
    c.commit(); c.execute("INSERT INTO f(f) VALUES('optimize')"); c.commit(); c.close()
    sz=os.path.getsize(path)
    gz=path+'.gz'
    with open(path,'rb') as fi, gzip.open(gz,'wb',6) as fo: shutil.copyfileobj(fi,fo,1024*1024)
    print(f'window uni={with_uni}: {nwins} wins DB={sz/1024/1024:.1f}MB projected={sz*factor/1024/1024:.0f}MB gz={os.path.getsize(gz)/1024/1024:.1f}MB projected_gz={os.path.getsize(gz)*factor/1024/1024:.0f}MB ({time.time()-t0:.0f}s)')
    c=sqlite3.connect(path)
    for q in ['"伤寒"','"甘草" AND "草人"','"脉"','"人参"']:
        rows=c.execute('SELECT rowid FROM f WHERE f MATCH ? LIMIT 5',(q,)).fetchall()
        print('   ',q,len(rows),rows[:2])
    c.close()

build(r'd:\zhognyi\_source\m_win_uni.db', True)
build(r'd:\zhognyi\_source\m_win_bi.db', False)
