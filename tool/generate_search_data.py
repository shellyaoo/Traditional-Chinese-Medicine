# -*- coding: utf-8 -*-
"""生成全文检索 + 拼音数据。

产物：
  _source/search.db                 原始 SQLite（不打包）
  assets/data/search.db.gz          压缩检索库（全文窗口索引 + 篇名拼音）
  assets/data/book_pinyin.json      书名/作者拼音（启动加载）
  assets/data/char_pinyin.json.gz   汉字全部读音 + 同音字分组
  同音字表.csv                      便于直接查看的字表

运行：python tool/generate_search_data.py
"""
import csv
import glob
import gzip
import io
import json
import os
import re
import shutil
import sqlite3
import sys
import time
from collections import Counter

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8')

from pypinyin import pinyin, Style
from pypinyin.pinyin_dict import pinyin_dict

ROOT = r'd:\zhognyi\tcm_app'
SRC = r'd:\zhognyi\_source\utf8'
ASSETS = os.path.join(ROOT, 'assets', 'data')
OUT_DB = r'd:\zhognyi\_source\search.db'
CSV_PATH = r'd:\zhognyi\同音字表.csv'

WINDOW = 5000
ROWID_BOOK_FACTOR = 100000
DB_VERSION = 1

HEADING_RE = re.compile(r'^[<＜]\s*篇名\s*[>＞]\s*(.*)$')
TOC_RE = re.compile(r'^[<＜]\s*目录\s*[>＞]\s*(.*)$')
META_RE = re.compile(r'^(书名|作者|朝代|年份)\s*[:：]\s*(.*)$')
MAX_PARA = 700

# 清理源文本中的转码残留与占位符（只影响生成的资源，源文件不动）：
# \x 加粗标记残留、KT 缺字占位、连续半角问号、Unicode 私用区字符 → 统一为「□」
KT_RE = re.compile(r'\bKT\b')
PUA_RE = re.compile('[\uE000-\uF8FF]')
clean_stats = {'markers': 0, 'kt': 0, 'q': 0, 'pua': 0}


def clean(raw):
    clean_stats['markers'] += raw.count(r'\x')
    raw = raw.replace(r'\x', '')
    clean_stats['kt'] += len(KT_RE.findall(raw))
    raw = KT_RE.sub('□', raw)
    clean_stats['q'] += raw.count('??')
    raw = raw.replace('??', '□')
    clean_stats['pua'] += len(PUA_RE.findall(raw))
    return PUA_RE.sub('□', raw)


def is_han(ch):
    cp = ord(ch)
    return (0x4E00 <= cp <= 0x9FFF or 0x3400 <= cp <= 0x4DBF
            or 0x20000 <= cp <= 0x2A6DF or 0x2A700 <= cp <= 0x2B73F
            or 0xF900 <= cp <= 0xFAFF)


def han_only(text):
    return ''.join(ch for ch in text if is_han(ch))


def parse(raw, fallback):
    lines = raw.replace('\r\n', '\n').replace('\r', '\n').split('\n')
    title = None
    author = ''
    body = []
    para = []
    sections = []
    volume = ''
    cur_title = None
    cur_volume = ''
    cur_start = 0
    blank = 0

    def flush():
        nonlocal para
        if para:
            if body:
                body.append('\n')
            body.append(''.join(para))
            para = []

    def close():
        nonlocal cur_title
        flush()
        if cur_title is not None:
            sections.append({
                't': cur_title, 'v': cur_volume,
                's': cur_start, 'e': len(''.join(body)),
            })
            cur_title = None

    for raw_line in lines:
        t = raw_line.strip()
        if not t:
            blank += 1
            continue
        m = META_RE.match(t)
        if m:
            v = m.group(2).strip()
            g = m.group(1)
            if g == '书名' and v:
                title = title or v
            elif g == '作者' and v:
                author = v
            continue
        m = TOC_RE.match(t)
        if m:
            rest = m.group(1).strip()
            if rest:
                volume = re.sub(
                    r'\s*·\s*', ' · ',
                    rest.replace('\\', ' · ').replace('/', ' · '),
                ).strip()
            continue
        m = HEADING_RE.match(t)
        if m:
            name = m.group(1).strip()
            close()
            blank = 0
            if title is None:
                if name:
                    title = name
            elif name and name != title:
                cur_title = name
                cur_volume = volume
                cur_start = len(''.join(body))
            continue
        if blank > 0:
            flush()
            blank = 0
        content = t[3:].strip() if t.startswith('内容：') else t
        if content:
            para.append(content)
            if len(''.join(para)) >= MAX_PARA:
                flush()
    close()
    text = ''.join(body)
    if not sections:
        sections = [{'t': '全文', 'v': '', 's': 0, 'e': len(text)}]
    sections = [s for s in sections if text[s['s']:s['e']].strip()]
    return (title or fallback).strip(), author.strip(), text, sections


TONE_MAP = str.maketrans({
    'ā': 'a', 'á': 'a', 'ǎ': 'a', 'à': 'a',
    'ē': 'e', 'é': 'e', 'ě': 'e', 'è': 'e',
    'ī': 'i', 'í': 'i', 'ǐ': 'i', 'ì': 'i',
    'ō': 'o', 'ó': 'o', 'ǒ': 'o', 'ò': 'o',
    'ū': 'u', 'ú': 'u', 'ǔ': 'u', 'ù': 'u',
    'ǖ': 'v', 'ǘ': 'v', 'ǚ': 'v', 'ǜ': 'v', 'ü': 'v',
})


def toneless(py):
    return py.translate(TONE_MAP).replace('ü', 'v')


def pinyin_of(text):
    """返回每个汉字的拼音数组（不含标点）。"""
    han = han_only(text)
    if not han:
        return []
    try:
        return [item[0] for item in pinyin(
            han, style=Style.TONE, heteronym=False,
            errors=lambda chars: list(chars), neutral_tone_with_five=True,
        )]
    except Exception:
        return []


def search_keys(pys):
    full = ''.join(toneless(p) for p in pys)
    initials = ''.join(toneless(p)[:1] for p in pys if p)
    return full, initials


def token_stream(text):
    """汉字 unigram + 相邻 bigram；仅用于全文召回（detail=none 不存位置）。"""
    out = []
    run = []

    def flush():
        if not run:
            return
        out.extend(run)
        for i in range(len(run) - 1):
            out.append(run[i] + run[i + 1])
        run.clear()

    for ch in text:
        if is_han(ch):
            run.append(ch)
        else:
            flush()
    flush()
    return ' '.join(out)


def main():
    os.makedirs(ASSETS, exist_ok=True)
    files = sorted(glob.glob(os.path.join(SRC, '*.txt')))
    print(f'源文件 {len(files)} 个')

    if os.path.exists(OUT_DB):
        os.remove(OUT_DB)
    db = sqlite3.connect(OUT_DB)
    db.execute('PRAGMA journal_mode=OFF')
    db.execute('PRAGMA synchronous=OFF')
    db.execute('PRAGMA temp_store=MEMORY')
    db.execute('PRAGMA cache_size=-300000')
    db.execute(
        "CREATE VIRTUAL TABLE ft USING fts5(tokens, "
        "tokenize='unicode61', content='', detail=none)"
    )
    db.execute(
        'CREATE TABLE section_py('
        'book_id INTEGER NOT NULL, sec_idx INTEGER NOT NULL, '
        'full TEXT NOT NULL, initials TEXT NOT NULL, py TEXT NOT NULL)'
    )
    db.execute('CREATE INDEX idx_section_py_book ON section_py(book_id, sec_idx)')
    db.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)')

    book_pinyin = {}
    section_pinyin = {}
    char_freq = Counter()
    total_sections = 0
    t0 = time.time()
    ft_buf = []
    py_buf = []

    def flush_ft():
        nonlocal ft_buf
        if ft_buf:
            db.executemany(
                'INSERT INTO ft(rowid, tokens) VALUES (?, ?)', ft_buf)
            ft_buf = []

    def flush_py():
        nonlocal py_buf
        if py_buf:
            db.executemany(
                'INSERT INTO section_py(book_id, sec_idx, full, initials, py) '
                'VALUES (?, ?, ?, ?, ?)', py_buf)
            py_buf = []

    for fi, fp in enumerate(files):
        name = os.path.basename(fp)
        id_str = name[:-4]
        try:
            bid = int(id_str)
        except ValueError:
            continue
        raw = open(fp, encoding='utf-8').read()
        title, author, text, sections = parse(clean(raw), f'古籍 {id_str}')
        if not sections:
            continue

        char_freq.update(ch for ch in text if is_han(ch))

        tp = pinyin_of(title)
        af, ai = search_keys(pinyin_of(author))
        tf, ti = search_keys(tp)
        book_pinyin[str(bid)] = {
            'p': ' '.join(tp), 'f': tf, 'i': ti,
            'af': af, 'ai': ai,
        }

        # 按章节聚合到约 5000 字的检索窗口；每篇完整落在同一窗口内，
        # 因此不会漏掉跨窗口的词，篇名也会进入全文索引。
        chunks = []
        chunk_parts = []
        chunk_len = 0
        for si, sec in enumerate(sections):
            seg = text[sec['s']:sec['e']]
            sp = pinyin_of(sec['t'])
            sf, sinit = search_keys(sp)
            py_buf.append((bid, si, sf, sinit, ' '.join(sp)))
            section_pinyin.setdefault(str(bid), []).append(' '.join(sp))
            total_sections += 1

            part = sec['t'] + '\n' + seg
            if chunk_parts and chunk_len + len(seg) > WINDOW:
                chunks.append('\n'.join(chunk_parts))
                chunk_parts = []
                chunk_len = 0
            chunk_parts.append(part)
            chunk_len += len(seg)
        if chunk_parts:
            chunks.append('\n'.join(chunk_parts))

        for wi, chunk in enumerate(chunks):
            ft_buf.append((bid * ROWID_BOOK_FACTOR + wi, token_stream(chunk)))
            if len(ft_buf) >= 800:
                flush_ft()
        if len(py_buf) >= 3000:
            flush_py()

        if (fi + 1) % 100 == 0:
            print(f'  {fi + 1}/{len(files)}  {time.time() - t0:.0f}s', flush=True)

    flush_ft()
    flush_py()
    db.commit()
    print('optimize FTS...')
    db.execute("INSERT INTO ft(ft) VALUES('optimize')")
    db.commit()
    db.execute('INSERT INTO meta(k, v) VALUES(?, ?)', ('version', str(DB_VERSION)))
    db.execute('INSERT INTO meta(k, v) VALUES(?, ?)', ('books', str(len(book_pinyin))))
    db.execute('INSERT INTO meta(k, v) VALUES(?, ?)', ('sections', str(total_sections)))
    db.commit()
    db.close()

    with open(OUT_DB, 'rb') as fi, gzip.open(
            os.path.join(ASSETS, 'search.db.gz'), 'wb', compresslevel=6) as fo:
        shutil.copyfileobj(fi, fo, 1024 * 1024)

    with open(os.path.join(ASSETS, 'book_pinyin.json'), 'w',
              encoding='utf-8') as f:
        json.dump(book_pinyin, f, ensure_ascii=False, separators=(',', ':'))

    sec_raw = json.dumps(section_pinyin, ensure_ascii=False,
                         separators=(',', ':')).encode('utf-8')
    with gzip.open(os.path.join(ASSETS, 'section_pinyin.json.gz'),
                   'wb', compresslevel=9) as f:
        f.write(sec_raw)

    # ---- 汉字全部读音 + 同音字 ----
    readings = {}
    groups = {}
    all_chars = set(pinyin_dict.keys())
    for cp, value in pinyin_dict.items():
        ch = chr(cp)
        if not is_han(ch):
            continue
        pys = [p for p in value.split(',') if p]
        if not pys:
            continue
        readings[ch] = pys
        for p in pys:
            groups.setdefault(p, []).append(ch)

    # 同音字按古籍字频排序，常用字在前
    for p, chars in groups.items():
        chars.sort(key=lambda c: (-char_freq.get(c, 0), ord(c)))

    char_data = {'r': readings, 'h': groups}
    raw_char = json.dumps(char_data, ensure_ascii=False,
                          separators=(',', ':')).encode('utf-8')
    with gzip.open(os.path.join(ASSETS, 'char_pinyin.json.gz'),
                   'wb', compresslevel=9) as f:
        f.write(raw_char)

    # ---- 可读 CSV：每个字 × 每个读音一行 ----
    with open(CSV_PATH, 'w', encoding='utf-8-sig', newline='') as f:
        w = csv.writer(f)
        w.writerow(['汉字', '读音', '全部读音', '是否多音字',
                    '该读音的同音字（按古籍字频排序）', '古籍出现次数'])
        ordered = sorted(readings.keys(),
                         key=lambda c: (-char_freq.get(c, 0), ord(c)))
        for ch in ordered:
            pys = readings[ch]
            all_py = '、'.join(pys)
            for p in pys:
                w.writerow([
                    ch, p, all_py, '是' if len(pys) > 1 else '否',
                    ''.join(groups.get(p, [])), char_freq.get(ch, 0),
                ])

    def mb(path):
        return os.path.getsize(path) / 1024 / 1024

    print(f'完成：{len(book_pinyin)} 部，{total_sections} 篇，'
          f'{len(readings)} 个汉字，{len(groups)} 个读音')
    print(f'清理：\\x {clean_stats["markers"]}、KT {clean_stats["kt"]}、'
          f'问号 {clean_stats["q"]}、私用区 {clean_stats["pua"]}')
    print(f'  search.db       {mb(OUT_DB):.1f} MB')
    print(f'  search.db.gz    {mb(os.path.join(ASSETS, "search.db.gz")):.1f} MB')
    print(f'  book_pinyin     {mb(os.path.join(ASSETS, "book_pinyin.json")):.2f} MB')
    print(f'  char_pinyin.gz  {mb(os.path.join(ASSETS, "char_pinyin.json.gz")):.2f} MB')
    print(f'  CSV             {CSV_PATH}')


if __name__ == '__main__':
    main()
