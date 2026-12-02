#!/usr/bin/env python3
"""manual.md 내용을 manual.html 안의 예비 사본(파일을 직접 열었을 때 쓰는 내장본)에 그대로 복사한다.
사용: python tools/sync-manual.py        (manual.md를 고친 뒤 실행)
     python tools/sync-manual.py --check (둘이 같은지만 확인 — 다르면 종료 코드 1)"""
import sys, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
md = (root / 'manual.md').read_text(encoding='utf-8').rstrip('\n') + '\n'
html_p = root / 'manual.html'
html = html_p.read_text(encoding='utf-8')
tag = '<script type="text/markdown" id="fallback">'
i = html.index(tag) + len(tag); j = html.index('</script>', i)
if '</script' in md:
    sys.exit('manual.md에 </script 글자가 있어 내장본에 넣을 수 없습니다')
if '--check' in sys.argv:
    same = html[i:j] == md
    print('[확인] manual.html 내장본이 manual.md와 ' + ('같음' if same else '다름 — python tools/sync-manual.py 실행'))
    sys.exit(0 if same else 1)
html_p.write_text(html[:i] + md + html[j:], encoding='utf-8')
print('[완료] manual.md → manual.html 내장본 복사')
