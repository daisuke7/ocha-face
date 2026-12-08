# 吹き出し用フォントの収録文字を生成する: ASCII + JIS X 0208 非漢字(1〜8区) + 第1水準漢字(16〜47区) + 追加記号
# Usage: python3 tools/make_charset.py > tools/charset.txt
import sys


def euc_rows(hi_from, hi_to):
    out = []
    for hi in range(hi_from, hi_to + 1):
        for lo in range(0xA1, 0xFF):
            try:
                ch = bytes([hi, lo]).decode("euc_jp")
            except UnicodeDecodeError:
                continue
            if len(ch) == 1:
                out.append(ch)
    return out


chars = [chr(c) for c in range(0x20, 0x7F)]
chars += euc_rows(0xA1, 0xA8)
chars += euc_rows(0xB0, 0xCF)
chars += ["…", "〜", "～", "！", "？", "♪", "♡"]
seen = []
for c in chars:
    if c not in seen and ord(c) < 0x10000:
        seen.append(c)
sys.stdout.write("".join(seen))
