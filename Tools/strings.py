#!/usr/bin/env python3
"""Tạo String Catalog từ các tệp .txt cạnh đây và báo chữ nào trong mã chưa có bản dịch.
Chạy: python3 Tools/strings.py"""
import json, pathlib, re, sys
here = pathlib.Path(__file__).parent; root = here.parent
LANGS = ['vi', 'en', 'ko', 'ja', 'zh-Hans', 'es', 'th']
HOLE = re.compile(r'%(?:@|lld)')

def rows(name):
    for line in (here / name).read_text().splitlines():
        if line and not line.startswith('# vi'): yield line.replace('\\n', '\n').split('|')

def catalog(path, items):
    strings = {}
    for key, values in items:
        assert len(values) == 7 and all(values), (key, len(values))
        assert key not in strings, 'trùng: ' + key
        for v in values: assert HOLE.findall(v) == HOLE.findall(values[0]), (key, v)
        strings[key] = {'extractionState': 'manual', 'localizations': {l: {'stringUnit': {'state': 'translated', 'value': v}} for l, v in zip(LANGS, values)}}
    path.write_text(json.dumps({'sourceLanguage': 'vi', 'strings': strings, 'version': '1.0'}, ensure_ascii=False, indent=2) + '\n')
    return strings

main = catalog(root / 'Shared/Localizable.xcstrings', [(r[0], r) for r in rows('translations.txt')])
catalog(root / 'App/InfoPlist.xcstrings', [(r[0], r[1:]) for r in rows('plist.txt')])
catalog(root / 'App/AppShortcuts.xcstrings', [(r[0], r) for r in rows('phrases.txt')])

used = set()
literal = re.compile(r'"((?:[^"\\\n]|\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|\\.)*)"')
hole = re.compile(r'\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)')
ignore = {'○', '✓', '…', '\n…\n', '○ ', '✓ ', '• ', 'đ', 'Đ', '•', '#•'} | {'Tiếng Việt', '한국어', '日本語', '简体中文', 'Español', 'ไทย'}
for f in [*root.glob('App/*.swift'), *root.glob('Widgets/*.swift'), *root.glob('Shared/**/*.swift')]:
    if f.name == 'NoteChart.swift': continue  # chỉ có mẫu tìm, không có chữ hiện ra
    for line in f.read_text().splitlines():
        if line.strip().startswith('//') or 'NSLog' in line or 'fatalError' in line or '// câu mẫu' in line: continue
        for m in literal.finditer(line):
            text = m[1].replace('\\n', '\n')
            if 'applicationName' in text: continue
            ints = lambda h: '%lld' if re.search(r'count|peak|i \+|question', h[0]) else '%@'
            key = hole.sub(ints, text)
            if key in main: used.add(key)
            elif re.search(r'[^\x00-\x7f]', key) and key not in ignore and 'Keep names' not in key and 'List the tasks' not in key:
                print('THIẾU', f.name, repr(key))
for key in main.keys() - used: print('THỪA', repr(key))
print(len(main), 'chuỗi ×', len(LANGS), 'ngôn ngữ')
