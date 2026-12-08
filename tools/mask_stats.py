#!/usr/bin/python3
"""実機を撮った動画から、上段の心拍・歩数（アイコンと数字）を毎フレーム追跡して塗りつぶす。

Usage: /usr/bin/python3 tools/mask_stats.py <input.mp4> [output.mp4]
  output 省略時は <input>_masked.mp4。ffmpeg / ffprobe が必要（numpy 等は不要）。

検出方法（フレームごと）:
  1. 赤いハート（R>170, G<130, B>70, R-G>70）の塊を中央値基準で拾う
  2. その右・同じ高さで緑の靴（G>130, G-R>40, G-B>20）の塊を拾う
  3. ハートの左端から靴の右 170px までで白っぽい画素（RGB とも >110）を探し、数字の右端・下端を決める
  4. その矩形（左右上 16px・下 12px の余白）を、矩形のすぐ上の行の平均色で塗り、縁 6px をぼかす
  検出できないフレームは直前のフレームの矩形を使う。

前提: 黒地の画面を撮った動画で、ハートがおおよそ画面上部（y=60〜360、x=220〜640。808×844 の動画で調整）にあること。
撮り方が大きく違う場合は SEARCH_* を調整する。音声はそのままコピーし、映像は H.264（crf 18）で再エンコードする。
回転メタデータ付きの動画（スマホの縦撮り等）は ffmpeg の自動回転後の画素で処理し、出力は回転済みの向きで保存する。
"""
import json
import subprocess
import sys
from fractions import Fraction

SEARCH_Y = (60, 360)
SEARCH_X = (220, 640)
EDGE = 6


def probe(path):
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_streams", "-of", "json", path],
        check=True, capture_output=True, text=True).stdout
    s = json.loads(out)["streams"][0]
    w, h = s["width"], s["height"]
    rot = 0
    for sd in s.get("side_data_list", []):
        if "rotation" in sd:
            rot = int(sd["rotation"])
    if rot % 180 != 0:
        w, h = h, w  # ffmpeg は既定で自動回転してから出力する
    return w, h, str(Fraction(s["r_frame_rate"]))


def med(v):
    v = sorted(v)
    return v[len(v) // 2]


def cluster(pts, r):
    if len(pts) < 6:
        return None
    mx = med([p[0] for p in pts])
    my = med([p[1] for p in pts])
    c = [p for p in pts if abs(p[0] - mx) < r and abs(p[1] - my) < r]
    if len(c) < 6:
        return None
    return min(p[0] for p in c), min(p[1] for p in c), max(p[0] for p in c), max(p[1] for p in c)


def find_box(f, W, H):
    pk = []
    for y in range(*SEARCH_Y):
        row = y * W * 3
        for x in range(*SEARCH_X):
            i = row + x * 3
            r, g, b = f[i], f[i + 1], f[i + 2]
            if r > 170 and g < 130 and b > 70 and r - g > 70:
                pk.append((x, y))
    h = cluster(pk, 30)
    if not h:
        return None
    hcy = (h[1] + h[3]) // 2
    gr = []
    for y in range(max(0, hcy - 30), min(H, hcy + 30)):
        row = y * W * 3
        for x in range(h[2], min(W, h[2] + 200)):
            i = row + x * 3
            r, g, b = f[i], f[i + 1], f[i + 2]
            if g > 130 and g - r > 40 and g - b > 20:
                gr.append((x, y))
    s = cluster(gr, 30)
    if not s:
        return None
    top = min(h[1], s[1])
    bot = max(h[3], s[3])
    right = s[2]
    wb = bot
    for y in range(max(0, top - 6), min(H, bot + 14)):
        row = y * W * 3
        for x in range(h[0], min(W, s[2] + 170)):
            i = row + x * 3
            if min(f[i], f[i + 1], f[i + 2]) > 110:
                if x > right:
                    right = x
                if y > wb:
                    wb = y
    return [h[0] - 16, top - 16, right + 16, wb + 12]


def paint(f, W, H, box):
    x0, y0 = max(0, box[0]), max(0, box[1])
    x1, y1 = min(W, box[2]), min(H, box[3])
    if x1 <= x0 or y1 <= y0:
        return
    ys = max(0, y0 - 3)
    n = sr = sg = sb = 0
    for x in range(x0, x1):
        i = (ys * W + x) * 3
        sr += f[i]
        sg += f[i + 1]
        sb += f[i + 2]
        n += 1
    c = (sr // n, sg // n, sb // n)
    for y in range(y0, y1):
        dy = min(y - y0, y1 - 1 - y)
        for x in range(x0, x1):
            d = min(dy, x - x0, x1 - 1 - x)
            i = (y * W + x) * 3
            if d >= EDGE:
                f[i], f[i + 1], f[i + 2] = c
            else:
                a = (d + 1) / (EDGE + 1)
                for k in range(3):
                    f[i + k] = int(f[i + k] * (1 - a) + c[k] * a)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else src.rsplit(".", 1)[0] + "_masked.mp4"
    W, H, fps = probe(src)
    dec = subprocess.Popen(["ffmpeg", "-v", "error", "-i", src, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                           stdout=subprocess.PIPE)
    enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24",
                            "-s", f"{W}x{H}", "-r", fps, "-i", "-", "-i", src,
                            "-map", "0:v", "-map", "1:a?", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                            "-crf", "18", "-c:a", "copy", "-shortest", dst], stdin=subprocess.PIPE)
    size = W * H * 3
    prev = None
    frames = missed = 0
    while True:
        buf = dec.stdout.read(size)
        if len(buf) < size:
            break
        f = bytearray(buf)
        box = find_box(f, W, H)
        if box is None:
            missed += 1
            box = prev
        prev = box
        if box:
            paint(f, W, H, box)
        enc.stdin.write(f)
        frames += 1
    enc.stdin.close()
    dec.wait()
    enc.wait()
    print(f"{dst}: {frames} frames, {W}x{H}@{fps}, 検出できず直前の矩形を使ったフレーム {missed}")
    if frames and missed == frames:
        print("警告: 一度も検出できなかった（塗りつぶしなし）。SEARCH_X / SEARCH_Y を確認すること", file=sys.stderr)


if __name__ == "__main__":
    main()
