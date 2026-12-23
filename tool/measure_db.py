import re, sqlite3, os, glob, time, gzip, shutil, sys

SRC = r'd:\zhognyi\_source\utf8'
OUT_DIR = r'd:\zhognyi\tcm_app\assets\data'

HEADING_RE = re.compile(r'^[<＜]\s*篇名\s*[>＞]\s*(.*)$')
TOC_RE = re.compile(r'^[<＜]\s*目录\s*[>＞]\s*(.*)$')
META_RE = re.compile(r'^(书名|作者|朝代|年份)\s*[:：]\s*(.*)$')
MAX_PARA = 700

def parse(raw, fallback):
    lines = raw.replace('\r\n','\n').replace('\r','\n').split('\n')
    title=None; author=''; dynasty=''; year=''
    body=[]; para=[]; sections=[]
    volume=''; cur_title=None; cur_volume=''; cur_start=0; blank_run=0
    def flush_para():
        nonlocal para
        if not para: return
        if body: body.append('\n')
        body.append(''.join(para)); para=[]
    def close_section():
        nonlocal cur_title
        flush_para()
        if cur_title is not None:
            sections.append({'t':cur_title,'v':cur_volume,'s':cur_start,'e':len(''.join(body))})
            cur_title=None
    for raw_line in lines:
        t=raw_line.strip()
        if not t:
            blank_run+=1; continue
        m=META_RE.match(t)
        if m:
            v=m.group(2).strip(); g=m.group(1)
            if g=='书名' and v: title=title or v
            elif g=='作者' and v: author=v
            elif g=='朝代' and v: dynasty=v
            elif g=='年份' and v: year=v
            continue
        m=TOC_RE.match(t)
        if m:
            rest=m.group(1).strip()
            if rest: volume=re.sub(r'\s*·\s*',' · ',rest.replace('\\',' · ').replace('/',' · ')).strip()
            continue
        m=HEADING_RE.match(t)
        if m:
            name=m.group(1).strip()
            close_section(); blank_run=0
            if title is None:
                if name: title=name
            elif name and name!=title:
                cur_title=name; cur_volume=volume; cur_start=len(''.join(body))
            continue
        if blank_run>0:
            flush_para(); blank_run=0
        content = t[3:].strip() if t.startswith('内容：') else t
        if not content: continue
        para.append(content)
        if len(''.join(para))>=MAX_PARA: flush_para()
    close_section()
    text=''.join(body)
    if not sections:
        sections=[{'t':'全文','v':'','s':0,'e':len(text)}]
    sections=[s for s in sections if text[s['s']:s['e']].strip()]
    return (title or fallback).strip(), text, sections

def is_cjk(cp):
    return (0x4E00<=cp<=0x9FFF) or (0x3400<=cp<=0x4DBF) or (0x20000<=cp<=0x2A6DF) or (0x2A700<=cp<=0x2B73F) or (0xF900<=cp<=0xFAFF)

def space_cjk(s):
    out=[]; prev=False
    for ch in s:
        if is_cjk(ord(ch)):
            if prev: out.append(' ')
            out.append(ch); prev=True
        else:
            out.append(ch); prev=ch.isalnum()
    return ''.join(out)

files=sorted(glob.glob(os.path.join(SRC,'*.txt')))
print(f'books: {len(files)}')

def build(dbpath, contentless):
    if os.path.exists(dbpath): os.remove(dbpath)
    conn=sqlite3.connect(dbpath)
    conn.execute('PRAGMA journal_mode=OFF')
    conn.execute('PRAGMA synchronous=OFF')
    conn.execute('PRAGMA temp_store=MEMORY')
    conn.execute('PRAGMA cache_size=-200000')
    if contentless:
        conn.execute('CREATE VIRTUAL TABLE sections_fts USING fts5(book_id UNINDEXED, section_idx UNINDEXED, title UNINDEXED, content, content="", tokenize="unicode61")')
    else:
        conn.execute('CREATE VIRTUAL TABLE sections_fts USING fts5(book_id UNINDEXED, section_idx UNINDEXED, title, content, tokenize="unicode61")')
    t0=time.time(); nsec=0; nbooks=0
    BATCH=2000
    buf=[]
    def flush():
        nonlocal buf
        if buf:
            conn.executemany('INSERT INTO sections_fts(book_id,section_idx,title,content) VALUES (?,?,?,?)', buf)
            buf=[]
    for fp in files:
        name=os.path.basename(fp); idstr=name[:-4]; bid=int(idstr)
        raw=open(fp,encoding='utf-8').read()
        title,text,sections=parse(raw, f'古籍 {idstr}')
        if not sections: continue
        nbooks+=1
        for i,s in enumerate(sections):
            seg=text[s['s']:s['e']]
            idx=space_cjk(s['t'])+'\n'+space_cjk(seg)
            buf.append((bid,i,s['t'],idx)); nsec+=1
            if len(buf)>=BATCH: flush()
    flush()
    conn.commit()
    print('  optimize...')
    conn.execute('INSERT INTO sections_fts(sections_fts) VALUES("optimize")')
    conn.commit()
    conn.close()
    dt=time.time()-t0
    sz=os.path.getsize(dbpath)
    print(f'  contentless={contentless}: {nbooks} books {nsec} sections in {dt:.0f}s, DB={sz/1024/1024:.1f}MB')
    gz=dbpath+'.gz'
    with open(dbpath,'rb') as fi, gzip.open(gz,'wb',compresslevel=6) as fo:
        shutil.copyfileobj(fi,fo,length=1024*1024)
    gsz=os.path.getsize(gz)
    print(f'    gzipped={gsz/1024/1024:.1f}MB')
    return sz,gsz

tmp1=os.path.join(OUT_DIR,'_search_content.db')
tmp2=os.path.join(OUT_DIR,'_search_contentless.db')
build(tmp1, False)
build(tmp2, True)
