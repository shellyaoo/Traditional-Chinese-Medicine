# -*- coding: utf-8 -*-
import re, sqlite3, os, glob, time, sys, io, json
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8')

SRC = r'd:\zhognyi\_source\utf8'
IDX = r'd:\zhognyi\tcm_app\assets\data\index.json'

HEADING_RE = re.compile(r'^[<＜]\s*篇名\s*[>＞]\s*(.*)$')
TOC_RE = re.compile(r'^[<＜]\s*目录\s*[>＞]\s*(.*)$')
META_RE = re.compile(r'^(书名|作者|朝代|年份)\s*[:：]\s*(.*)$')
MAX_PARA = 700

def parse(raw, fallback):
    lines = raw.replace('\r\n','\n').replace('\r','\n').split('\n')
    title=None; body=[]; para=[]; sections=[]
    volume=''; cur_title=None; cur_volume=''; cur_start=0; blank=0
    def flush():
        nonlocal para
        if para:
            if body: body.append('\n')
            body.append(''.join(para)); para=[]
    def close():
        nonlocal cur_title
        flush()
        if cur_title is not None:
            sections.append((cur_title,cur_volume,cur_start,len(''.join(body)))); cur_title=None
    for rl in lines:
        t=rl.strip()
        if not t: blank+=1; continue
        m=META_RE.match(t)
        if m:
            v=m.group(2).strip()
            if m.group(1)=='书名' and v: title=title or v
            continue
        m=TOC_RE.match(t)
        if m:
            rest=m.group(1).strip()
            if rest: volume=re.sub(r'\s*·\s*',' · ',rest.replace('\\',' · ').replace('/',' · ')).strip()
            continue
        m=HEADING_RE.match(t)
        if m:
            name=m.group(1).strip(); close(); blank=0
            if title is None:
                if name: title=name
            elif name and name!=title:
                cur_title=name; cur_volume=volume; cur_start=len(''.join(body))
            continue
        if blank>0: flush(); blank=0
        c=t[3:].strip() if t.startswith('内容：') else t
        if c:
            para.append(c)
            if len(''.join(para))>=MAX_PARA: flush()
    close()
    text=''.join(body)
    if not sections: sections=[('全文','',0,len(text))]
    sections=[s for s in sections if text[s[2]:s[3]].strip()]
    return text, sections

def is_han(ch):
    cp=ord(ch); return 0x4E00<=cp<=0x9FFF or 0x3400<=cp<=0x4DBF

def tokens(text):
    out=[]; run=[]
    def flush():
        if not run: return
        out.extend(run)
        for i in range(len(run)-1): out.append(run[i]+run[i+1])
        run.clear()
    for ch in text:
        if is_han(ch): run.append(ch)
        else:
            flush()
    flush()
    return ' '.join(out)

idx=json.load(open(IDX,encoding='utf-8'))
total_chars=sum(b['l'] for b in idx['books'])
files=sorted(glob.glob(os.path.join(SRC,'*.txt')))[:60]
sample_chars=0; nsec=0
parsed=[]
for fp in files:
    raw=open(fp,encoding='utf-8').read()
    text,secs=parse(raw,'')
    if not secs: continue
    parsed.append((int(os.path.basename(fp)[:-4]),text,secs))
    sample_chars+=len(text); nsec+=len(secs)
factor=total_chars/sample_chars
print(f'sample chars={sample_chars} sections={nsec}; total chars={total_chars} factor={factor:.2f}')

def build(mode, path):
    if os.path.exists(path): os.remove(path)
    c=sqlite3.connect(path)
    c.execute('PRAGMA journal_mode=OFF'); c.execute('PRAGMA synchronous=OFF'); c.execute('PRAGMA temp_store=MEMORY'); c.execute('PRAGMA cache_size=-200000')
    c.execute("CREATE VIRTUAL TABLE f USING fts5(tokens, tokenize='unicode61', content='', detail=none)")
    t0=time.time(); buf=[]
    for bid,text,secs in parsed:
        if mode=='section':
            for i,(t,v,s,e) in enumerate(secs):
                buf.append((bid*1000000+i, tokens(t+'\n'+text[s:e])))
        else:
            buf.append((bid, tokens(text)))
        if len(buf)>=1000:
            c.executemany('INSERT INTO f(rowid,tokens) VALUES(?,?)',buf); buf=[]
    if buf: c.executemany('INSERT INTO f(rowid,tokens) VALUES(?,?)',buf)
    c.commit(); c.execute("INSERT INTO f(f) VALUES('optimize')"); c.commit(); c.close()
    sz=os.path.getsize(path)
    print(f'{mode}: sample DB={sz/1024/1024:.1f}MB -> projected {sz*factor/1024/1024:.0f}MB  ({time.time()-t0:.0f}s)')
    # quick query
    c=sqlite3.connect(path)
    for q in ['"伤寒"','"甘草" AND "草人"','"人参"']:
        rows=c.execute('SELECT rowid FROM f WHERE f MATCH ? LIMIT 5',(q,)).fetchall()
        print('   ',q,len(rows),rows[:2])
    c.close()

build('section', r'd:\zhognyi\_source\m_section.db')
build('book', r'd:\zhognyi\_source\m_book.db')
