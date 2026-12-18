#!/usr/bin/env python3
"""에뮬레이터 점검을 돕는 작은 도구.
  ui.py texts <화면.xml>            화면에 보이는 글자를 적어 준다
  ui.py find <화면.xml> <글자>      그 글자가 적힌 것의 가운데 좌표를 적어 준다 (없으면 빈 줄)
  ui.py notif <패키지>              표준 입력으로 받은 알림 목록에서 이 앱의 알림만 추려 준다
"""
import re
import sys
import xml.etree.ElementTree as ET


def nodes(path):
    try:
        root = ET.parse(path).getroot()
    except Exception:
        return []
    out = []
    for n in root.iter('node'):
        label = (n.get('text') or '').strip() or (n.get('content-desc') or '').strip()
        m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', n.get('bounds') or '')
        if not label or not m:
            continue
        x1, y1, x2, y2 = map(int, m.groups())
        if x2 <= x1 or y2 <= y1:
            continue
        out.append((label, (x1 + x2) // 2, (y1 + y2) // 2, n.get('clickable') == 'true'))
    return out


def main():
    cmd = sys.argv[1]
    if cmd == 'texts':
        seen = []
        for label, _, _, _ in nodes(sys.argv[2]):
            label = ' '.join(label.split())
            if label not in seen:
                seen.append(label)
        print(' | '.join(seen)[:1500])
    elif cmd == 'find':
        want = sys.argv[3]
        ns = nodes(sys.argv[2])
        for exact in (True, False):
            for clickable in (True, False):
                for label, x, y, c in ns:
                    hit = (label == want) if exact else (want in label)
                    if hit and (c or not clickable):
                        print(x, y)
                        return
        print('')
    elif cmd == 'notif':
        pkg = sys.argv[2]
        text = sys.stdin.read()
        for block in text.split('NotificationRecord(')[1:]:
            head = block.split('\n', 1)[0]
            if ('pkg=' + pkg) not in head:
                continue
            nid = re.search(r'\bid=(\d+)', head)
            title = re.search(r'android\.title=\w+ \((.*)\)', block)
            body = re.search(r'android\.text=\w+ \((.*)\)', block)
            acts = re.findall(r'\[\d+\] "([^"]*)" ->', block)
            print('알림 id=%s 제목=[%s] 내용=[%s] 단추=%s' % (
                nid.group(1) if nid else '?',
                title.group(1) if title else '',
                body.group(1) if body else '',
                acts))


main()
