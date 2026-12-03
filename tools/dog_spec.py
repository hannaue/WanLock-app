#!/usr/bin/env python3
"""WanLock のワンちゃんの表情データ(ここが元)。

このファイルを書き換えたら、次を実行して見本ページとアプリのコードを作り直す:
    python tools/dog_spec.py

出力:
    prototype/wanko_spec.js   … 見本ページ(prototype/wanko.html)が読む
    Tsumilog/DogSpec.swift    … アプリが読む(ウィジェットへは genproj.py がコピー)

座標:
    face … 顔の部品。鼻の上のまん中が原点。玉の表面に貼って、玉ごと回る
    body … 体まわりの飾り。1280×1280 の絵の座標。玉が回っても動かない
"""
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


# ---------------------------------------------------------------- 形の道具

def smooth(pts, n):
    """点のあいだを曲線(Catmull-Rom)でつないで n 区間に細かくする"""
    def at(i):
        return pts[max(0, min(len(pts) - 1, i))]
    out = []
    for k in range(n + 1):
        u = k / n * (len(pts) - 1)
        i = int(min(u, len(pts) - 1.0001))
        t = u - i
        p0, p1, p2, p3 = at(i - 1), at(i), at(i + 1), at(i + 2)

        def f(a, b, c, d):
            return 0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3)
        out.append([round(f(p0[0], p1[0], p2[0], p3[0]), 1), round(f(p0[1], p1[1], p2[1], p3[1]), 1)])
    return out


def line(a, b, n=8):
    return [[round(a[0] + (b[0] - a[0]) * i / n, 1), round(a[1] + (b[1] - a[1]) * i / n, 1)] for i in range(n + 1)]


def ellipse(cx, cy, rx, ry, n=32):
    return [[round(cx + rx * math.cos(2 * math.pi * i / n), 1), round(cy + ry * math.sin(2 * math.pi * i / n), 1)] for i in range(n + 1)]


def drop(cx, cy, s, angle=0.0, n=28):
    """しずく(とがった方が angle の向き。0 で上向き)"""
    base = [(0, -1.25), (0.42, -0.35), (0.58, 0.25), (0.42, 0.75), (0, 0.95), (-0.42, 0.75), (-0.58, 0.25), (-0.42, -0.35), (0, -1.25)]
    ca, sa = math.cos(angle), math.sin(angle)
    pts = [[cx + (x * ca - y * sa) * s, cy + (x * sa + y * ca) * s] for x, y in base]
    return smooth(pts, n)


def star4(cx, cy, r, n=40):
    """4つのとがりがあるキラキラの星"""
    pts = []
    for i in range(8):
        a = -math.pi / 2 + i * math.pi / 4
        rr = r if i % 2 == 0 else r * 0.43
        pts.append([cx + rr * math.cos(a), cy + rr * math.sin(a)])
    pts.append(pts[0])
    out = []
    for i in range(8):
        out += line(pts[i], pts[i + 1], 5)[:-1]
    out.append(out[0])
    return [[round(x, 1), round(y, 1)] for x, y in out]


def heart(cx, cy, s, n=48):
    pts = []
    for i in range(n + 1):
        t = 2 * math.pi * i / n
        x = 16 * math.sin(t) ** 3
        y = -(13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t))
        pts.append([round(cx + x * s, 1), round(cy + y * s, 1)])
    return pts


def turned(pts, cx, cy, deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return [[round(cx + (x - cx) * c - (y - cy) * s, 1), round(cy + (x - cx) * s + (y - cy) * c, 1)] for x, y in pts]


def mirror(pts):
    return [[-x, y] for x, y in pts]


def at(px, py):
    """送ってもらった絵を 420px にそろえて測った位置(体のまん中が 210,210)を、体の座標に"""
    return [round(630 + (px - 210) * 3.63, 1), round(700 + (py - 210) * 3.63, 1)]


def ats(*pts):
    return [at(x, y) for x, y in pts]


def rel(*pts):
    """同じく、鼻の上のまん中から測った位置(px)を、顔の座標に"""
    return [[round(x * 3.63, 1), round(y * 3.63, 1)] for x, y in pts]


def shape(pts, *, fill=None, stroke=None, width=0, closed=False):
    return {"pts": pts, "fill": fill, "stroke": stroke, "width": width, "closed": closed}


INK = "ink"          # 顔の線の色(体の色に合わせて黒か白)
FUR = "fur"          # 体の色
DEEP = "#1271A8"     # 体より濃い青(手の線など)
DARK = "#163049"     # 飾りの線
WATER = "#9EF1FF"


# ---------------------------------------------------------------- 目・口・耳(形が変わる部品)

EYES = {
    "base": {"L": [[-128, -92], [-97, -92], [-66, -92]], "R": [[80, -80], [106, -80], [132, -80]]},
    # 上から順に混ぜる(パラメータ名: 形)
    "morphs": [
        # 左右そろった目(images/91〜98)
        ("even", {"L": [[-136, -70], [-104, -70], [-72, -70]], "R": [[72, -70], [104, -70], [136, -70]]}),
        ("sulk", {"L": [[-75, -115], [-102, -104], [-130, -93]], "R": [[57, -110], [75, -92], [93, -75]]}),
        ("eyeSleep", {"L": [[-130, -84], [-98, -97], [-66, -86]], "R": [[80, -74], [107, -88], [134, -76]]}),
        ("eyeSmug", {"L": [[-120, -80], [-91, -73], [-62, -66]], "R": [[62, -66], [91, -73], [120, -80]]}),
        # ほっこり: 外側が下がった、まっすぐな目(images/89)
        ("eyeSlant", {"L": [[-120, -64], [-91, -74], [-62, -84]], "R": [[62, -84], [91, -74], [120, -64]]}),
        ("eyeSoft", {"L": [[-120, -72], [-93, -90], [-66, -96]], "R": [[80, -96], [106, -90], [130, -72]]}),
    ],
    # これらが出ているときは目を消す(星・サングラス・ハートの目)
    "hiddenBy": ["stars", "shades", "heartEyes"],
}

MOUTH = {
    "base": {"L": smooth([[-94, 53], [-92, 85], [-70, 100], [-46, 94], [-24, 80], [-6, 58]], 24),
             "R": smooth([[-6, 64], [6, 92], [26, 105], [46, 100], [66, 90], [78, 72]], 24)},
    "morphs": [
        ("even", {"L": smooth([[-94, 66], [-84, 92], [-58, 104], [-30, 98], [-10, 82], [0, 58]], 24),
                  "R": smooth([[0, 58], [10, 82], [30, 98], [58, 104], [84, 92], [94, 66]], 24)}),
        ("sulk", {"L": smooth([[-100, 40], [-90, 50], [-65, 65], [-30, 63], [-7, 50]], 24),
                  "R": smooth([[-7, 50], [8, 73], [33, 85], [55, 78], [70, 60]], 24)}),
    ],
}

EARS = {
    "down": {"L": [[372, 288], [300, 298], [220, 320], [150, 344], [95, 372], [62, 390], [48, 420], [58, 452], [90, 500], [130, 540], [175, 575]],
             "R": [[905, 296], [960, 306], [1020, 325], [1080, 345], [1140, 372], [1185, 400], [1200, 430], [1190, 465], [1160, 510], [1125, 550], [1090, 585]]},
    # 耳がピンと立つ(てれてれ・キラキラ・メロメロ)
    "up": {"L": [[345, 292], [290, 285], [230, 275], [175, 267], [135, 262], [115, 268], [108, 290], [118, 340], [135, 400], [152, 460], [170, 520]],
           "R": [[900, 285], [960, 278], [1020, 272], [1080, 266], [1140, 262], [1168, 266], [1180, 290], [1168, 345], [1148, 405], [1125, 465], [1100, 525]]},
}
# 立ち耳(up)のほかに、絵ごとに形がちがう耳。パラメータ名: 左右
EAR_SHAPES = [
    # ゾーッ(images/97): 横へ開いた丸い耳
    ("earWide", {"L": ats((143, 102), (120, 95), (95, 92), (72, 94), (60, 102), (58, 112), (63, 125), (70, 140), (78, 155), (86, 168), (94, 180)),
                 "R": ats((297, 107), (320, 99), (345, 97), (362, 101), (368, 110), (366, 122), (360, 135), (352, 148), (345, 158), (338, 168), (330, 180))}),
    # てれてれ(images/93): 上へ長くのびた耳
    ("earTall", {"L": ats((155, 88), (143, 77), (130, 67), (115, 57), (105, 52), (100, 54), (96, 70), (92, 95), (88, 120), (85, 145), (83, 172)),
                 "R": ats((268, 88), (280, 77), (295, 64), (310, 54), (322, 50), (328, 56), (332, 75), (335, 100), (337, 125), (338, 150), (338, 172))}),
    # まゆ上げ(images/91): 横へたれた丸い耳
    ("earDroop", {"L": ats((112, 124), (92, 138), (78, 150), (65, 162), (54, 175), (47, 186), (48, 194), (56, 201), (66, 205), (76, 208), (92, 211)),
                  "R": ats((324, 126), (340, 140), (352, 152), (362, 166), (372, 180), (376, 189), (373, 197), (364, 202), (354, 206), (344, 209), (328, 212))}),
    # べー(images/98): かたむいた丸い耳
    ("earTilt", {"L": ats((165, 99), (140, 87), (118, 76), (98, 68), (85, 65), (77, 70), (75, 82), (78, 100), (83, 120), (90, 138), (100, 156)),
                 "R": ats((302, 114), (325, 123), (345, 132), (362, 142), (374, 155), (377, 164), (373, 173), (366, 181), (358, 188), (350, 193), (338, 198))}),
]

# 体の輪郭(images/2 を、(630,700) から2度ごとに測った半径)
BODY_R = [489, 490, 491, 491, 488, 484, 492, 499, 505, 509, 513, 516, 518, 519, 518, 517, 515, 512, 507, 502, 496, 489, 483, 493, 499, 504, 505, 506, 504, 499, 
          499, 503, 504, 505, 504, 500, 496, 504, 508, 510, 510, 508, 511, 511, 511, 510, 507, 503, 499, 501, 507, 511, 514, 515, 514, 512, 508, 509, 511, 512, 
          512, 509, 506, 512, 517, 521, 522, 522, 520, 517, 511, 503, 502, 506, 509, 510, 510, 507, 504, 497, 498, 506, 512, 515, 516, 516, 513, 511, 511, 510, 
          509, 504, 499, 501, 506, 510, 510, 508, 502, 495, 499, 511, 521, 526, 529, 529, 527, 521, 512, 499, 498, 499, 498, 494, 486, 491, 499, 502, 503, 500, 
          494, 484, 490, 495, 497, 497, 495, 490, 489, 493, 497, 498, 499, 497, 494, 490, 485, 478, 483, 491, 496, 500, 502, 502, 501, 497, 492, 485, 491, 497, 
          500, 501, 498, 494, 486, 475, 487, 498, 506, 510, 511, 509, 504, 496, 484, 484, 487, 489, 489, 488, 486, 499, 508, 513, 516, 517, 516, 512, 505, 496]
BODY = [[round(630 + r * math.cos(math.pi * i / 90), 1), round(700 + r * math.sin(math.pi * i / 90), 1)] for i, r in enumerate(BODY_R)]


# ---------------------------------------------------------------- 飾り(パラメータの値がそのまま濃さになる)

def paw_left():
    """ほっぺに当てる左手(1.35倍に大きく、口にかからないよう外側へ)"""
    base = [[-190, 0], [-150, -12], [-125, 30], [-125, 120], [-148, 210], [-200, 236], [-262, 222], [-268, 190],
            [-236, 140], [-220, 80], [-214, 30], [-190, 0]]
    cx, cy = -195, 115
    return smooth([[cx - 40 + (x - cx) * 1.35, cy + 20 + (y - cy) * 1.35] for x, y in base], 40)


# うれし泣きの涙(images/17): 目のそばから外へふくらむ
JOY = [[150 + (x - 150) * 1.25, y] for x, y in [[150, -74], [200, -100], [260, -118], [320, -116], [366, -84], [370, -34], [340, 6], [296, 14], [250, -8], [210, -46], [150, -74]]]

DECOS = [
    # まゆ上げ(右の眉だけ)とうす水色の鼻まわり
    {"param": "muzzle", "space": "face", "order": "under", "shapes": [shape(ellipse(0, -22, 100, 36), fill="#A6ECFC", closed=True)]},
    {"param": "browRaise", "space": "face", "order": "over", "shapes": [shape(line([32, -184], [98, -150]), stroke=INK, width=20)]},
    # ゾーッ: 縦線とたくさんの汗
    {"param": "gloom", "space": "body", "order": "over", "shapes": [
        shape(ats((164, 117), (164, 165)), stroke="#0E5F9E", width=19),
        shape(ats((178, 115), (178, 157)), stroke="#0E5F9E", width=19),
        shape(ats((192, 113), (192, 154)), stroke="#0E5F9E", width=19)]},
    {"param": "sweatDrops", "space": "body", "order": "over", "shapes": [
        shape(smooth(ats((x - 7, y - 10), (x - 8, y), (x - 4, y + 8), (x + 4, y + 8), (x + 8, y), (x + 7, y - 10)), 18), stroke="#A4EFFF", width=23)
        for x, y in [(222, 128), (131, 174), (290, 175), (142, 259), (275, 259)]]},
    # うるっ: 右目の下の涙ひとつぶ
    {"param": "tearSmall", "space": "face", "order": "over", "shapes": [
        shape(drop(134, 42, 60), fill="#8ADCF7", stroke="#4DB8EA", width=8, closed=True),
        shape(ellipse(120, 52, 12, 18, 12), fill="#E8FBFF", closed=True)]},
    # てれてれ: ほっぺの線と、もじもじの線
    {"param": "blush", "space": "face", "order": "over", "shapes": [
        shape(smooth(rel(*p), 8), stroke="#1C74A8", width=16) for p in [
            [(-74, 10), (-71, 5), (-66, 2)], [(-64, 9), (-60, 4), (-55, 1)], [(51, 8), (55, 3), (60, 1)], [(61, 8), (66, 2), (72, -1)]]]},
    {"param": "wiggle", "space": "body", "order": "over", "shapes": [
        shape(smooth(ats(*p), 10), stroke="#3F83A6", width=15) for p in [
            [(58, 252), (61, 261), (69, 268)], [(66, 244), (68, 252), (74, 258)],
            [(351, 232), (355, 241), (356, 250)], [(361, 230), (365, 237), (365, 245)]]]},
    # ピクッ: 頭の右上の線
    {"param": "notice", "space": "body", "order": "over", "shapes": [
        shape(ats((250, 106), (257, 136)), stroke="#0F5F95", width=24),
        shape(ats((285, 116), (271, 145)), stroke="#0F5F95", width=24),
        shape(ats((306, 146), (278, 160)), stroke="#0F5F95", width=24)]},
    # あせっ: 汗と3本線(images/8 の位置: 右目の上あたり)
    {"param": "sweat", "space": "body", "order": "over", "shapes": [
        shape(drop(978, 520, 66), fill="#8FDDF7", stroke="#1E86C4", width=12, closed=True),
        shape(smooth([[958, 520], [954, 545], [966, 562]], 8), stroke="#E8FBFF", width=12),
        shape(line([786, 292], [798, 436]), stroke="#1E6CA6", width=22),
        shape(line([834, 286], [852, 448]), stroke="#1E6CA6", width=22),
        shape(line([882, 302], [904, 448]), stroke="#1E6CA6", width=22)]},
    # むかっ: 怒りマーク(大きく、少し左下)
    {"param": "anger", "space": "body", "order": "over", "shapes": [
        shape(smooth([[880 + (x - 955) * 2.5, 412 + (y - 395) * 2.5] for x, y in p], 10), stroke="#D8283A", width=30) for p in [
            [[905, 380], [935, 375], [940, 345]], [[970, 345], [975, 375], [1005, 380]],
            [[1005, 410], [975, 415], [970, 445]], [[940, 445], [935, 415], [905, 410]]]]},
    # ふふん: 口の右の小さな線
    {"param": "smirk", "space": "face", "order": "over", "shapes": [
        shape(smooth([[95, 15], [110, 22], [125, 36]], 8), stroke=INK, width=18),
        shape(smooth([[66, 86], [78, 70], [92, 58]], 8), stroke=INK, width=18)]},
    # ほっぺに手(images/11 の位置と大きさのまま。玉のカーブで小さくならないよう体の座標で描く)
    {"param": "paws", "space": "body", "order": "over", "shapes": [
        shape(smooth([[445, 928], [482, 955], [497, 1030], [487, 1110], [447, 1166], [390, 1152], [374, 1080], [398, 980], [445, 928]], 60),
              fill=FUR, stroke=DEEP, width=22, closed=True),
        shape(smooth([[820, 933], [860, 955], [886, 1030], [906, 1110], [890, 1166], [840, 1156], [795, 1110], [770, 1030], [782, 960], [820, 933]], 60),
              fill=FUR, stroke=DEEP, width=22, closed=True),
        shape(smooth([[506, 930], [524, 1000], [512, 1058]], 12), stroke=DEEP, width=18),
        shape(smooth([[752, 935], [733, 1000], [726, 1062]], 12), stroke=DEEP, width=18),
        shape(ellipse(615, 1072, 14, 10, 16), fill=INK, closed=True)]},
    # もぐもぐ: 口の横の線(images/12 のように口のすぐ外側)。体のふくらみはアプリ側で描く
    {"param": "munch", "space": "face", "order": "over", "shapes": [
        shape(smooth([[-120, -3], [-104, 53], [-100, 97], [-116, 128]], 14), stroke="#1F86B8", width=20),
        shape(smooth([[116, 6], [94, 53], [88, 97], [88, 131]], 14), stroke="#1F86B8", width=20)]},
    # 号泣: 目の下から体の下まで流れる滝のような涙(images/14 の位置のまま。目の下に描く)
    # (images/14 から、涙の帯の左右のふちを測ったもの。目の真下から平らに始まり、下へ行くほど広がる)
    {"param": "waterfall", "space": "body", "order": "under", "shapes": [
        shape(smooth([[558, 705], [541, 735], [501, 765], [479, 795], [470, 825], [461, 855], [439, 885], [409, 915], [388, 945],
                      [390, 975], [420, 1000], [461, 1022], [482, 1036], [495, 1030], [505, 1005], [520, 975], [540, 950], [551, 915],
                      [555, 880], [570, 850], [589, 825], [611, 795], [622, 765], [623, 735], [628, 705], [558, 705]], 80),
              fill="#74D0F3", stroke="#0B82BC", width=20, closed=True),
        shape(smooth([[772, 720], [770, 760], [770, 795], [779, 825], [794, 855], [804, 885], [807, 945], [816, 975], [829, 1005],
                      [835, 1040], [850, 1062], [905, 1062], [948, 1040], [959, 1005], [949, 975], [930, 945], [912, 915], [906, 885],
                      [903, 840], [890, 810], [865, 780], [850, 750], [843, 720], [772, 720]], 80),
              fill="#74D0F3", stroke="#0B82BC", width=20, closed=True)]},
    {"param": "chin", "space": "face", "order": "over", "shapes": [
        shape(line([-24, 122], [-34, 148]), stroke=INK, width=14),
        shape(line([6, 124], [14, 150]), stroke=INK, width=14)]},
    # キラキラの目
    {"param": "stars", "space": "face", "order": "over", "shapes": [
        shape(star4(x, y, 84), fill="#FFD92E", stroke=c, width=w, closed=True)
        for x, y in ((-104, -104), (110, -98)) for c, w in (("#F07A1A66", 34), ("#F0701A", 17))]},
    # キメッ: サングラスと、あごの手
    {"param": "shades", "space": "face", "order": "over", "shapes": [
        shape(smooth([[-152, -126], [-96, -130], [-40, -126], [-28, -112], [-32, -74], [-50, -40], [-92, -32], [-134, -42], [-160, -78], [-164, -112], [-152, -126]], 44), fill="#050505", closed=True),
        shape(smooth([[152, -126], [96, -130], [40, -126], [28, -112], [32, -74], [50, -40], [92, -32], [134, -42], [160, -78], [164, -112], [152, -126]], 44), fill="#050505", closed=True),
        shape(line([-34, -104], [34, -104]), stroke="#050505", width=16),
        shape(line([-134, -96], [-112, -106], 4), stroke="#9A9A9A", width=14),
        shape(line([62, -96], [84, -106], 4), stroke="#9A9A9A", width=14)]},
    # キメッ: あごの下の手。丸い手のひらから、2本の指が V の字に上へのびる(送ってもらった絵より)。
    # 体の下にはみ出すので、玉といっしょには曲げず、体の座標で描く
    # (images/16 の手の輪郭を、元の絵の座標のまま写し取ったもの)
    {"param": "shades", "space": "body", "order": "over", "shapes": [
        shape(smooth([[500, 1055], [527, 1057], [542, 1075], [555, 1100], [570, 1117], [600, 1087], [630, 1070], [665, 1062],
                      [690, 1067], [702, 1082], [697, 1100], [675, 1112], [645, 1127], [635, 1145], [640, 1170], [645, 1200],
                      [635, 1230], [610, 1255], [570, 1267], [530, 1265], [500, 1250], [482, 1225], [482, 1190], [495, 1160],
                      [505, 1132], [500, 1110], [490, 1090], [485, 1070], [500, 1055]], 90),
              fill=FUR, stroke="#0A7DB3", width=22, closed=True)]},
    # うれし泣き: 目の横の大きな涙
    {"param": "joyTears", "space": "face", "order": "over", "shapes": [
        shape(smooth([[k * x, y] for x, y in JOY], 48), fill="#74D0F3", stroke="#0B78AE", width=22, closed=True) for k in (-1, 1)] + [
        shape(smooth([[k * 362, -62], [k * 330, -84], [k * 292, -92]], 8), stroke="#E4FAFF", width=20) for k in (-1, 1)]},
    # メロメロ: 大きなハートの目(高い位置)、ピンクにぼんやり光るほっぺと赤い線、歯の見える開いた口
    # (images/18 で測った位置と大きさ。ハートはやわらかく光る太いふち、ほっぺはぼんやりした赤むらさきに太い赤線)
    {"param": "heartEyes", "space": "face", "order": "over", "shapes": [
        shape(ellipse(cx, 34, rx, ry), fill=c, closed=True) for cx in (-230, 206)
        for rx, ry, c in ((104, 80, "#8C8FBE55"), (88, 66, "#B08AA866"), (70, 52, "#CB7F9477"), (50, 36, "#D8788799"))] + [
        shape(line(a, b, 6), stroke="#B82A38", width=20) for a, b in [
            ([-270, 60], [-254, 10]), ([-238, 60], [-220, 16]), ([-204, 54], [-190, 24]),
            ([166, 58], [184, 14]), ([196, 58], [216, 12]), ([228, 56], [248, 14])]] + [
        shape(turned(heart(cx, -106, 6.3), cx, -106, k), fill="#F5A3BE", stroke=c, width=w, closed=True)
        for cx, k in ((-136, -9), (120, 9)) for c, w in (("#E45A8566", 50), ("#EA5688", 22))]},
    # べー: 口の左はしから、左下へ出す舌(images/98 の位置。赤ピンクに黒いふちと、まん中の線)
    {"param": "tongue", "space": "face", "order": "under", "shapes": [
        shape(smooth(rel((-23, 24), (-32, 34), (-38, 46), (-35, 56), (-26, 59), (-14, 54), (-6, 43), (-1, 24)), 36),
              fill="#F2607D", stroke=INK, width=22, closed=True),
        shape(smooth(rel((-12, 31), (-17, 38), (-22, 45)), 8), stroke="#B32B4E", width=16)]},
    # ブルブル(さむい): 体のまわりの点と線。回らずに、体が小さくふるえる
    {"param": "shiver", "space": "body", "order": "over", "shake": 7, "shapes": [
        shape(line(a, b, 4), stroke=INK, width=26)
        for a, b in [([478, 182], [516, 172]), ([798, 166], [830, 186]), ([62, 712], [68, 748]), ([110, 955], [126, 986]),
                     ([160, 1020], [186, 1048]), ([1194, 676], [1196, 702]), ([1194, 758], [1196, 790]), ([1158, 1002], [1166, 1026]),
                     ([1016, 1130], [1046, 1112])]] + [
        shape(ellipse(x, y, 17, 17, 12), fill=INK, closed=True)
        for x, y in [(590, 156), (702, 150), (895, 210), (86, 640), (250, 1110), (1100, 1076)]]},
]


# ---------------------------------------------------------------- 表情(ポーズ)

# fx, fy: 正面から見た鼻の位置 / rot: 顔の傾き / roll: 耳の回転 / それ以外: 部品の出具合(0〜1)
POSES = [
    ("normal", "ふつう", "いつも", {"fx": 2, "fy": 230}),
    ("lookUp", "見上げる", "勉強できた日", {"fx": 50, "fy": -180}),
    ("focus", "キリッ", "集中(勉強中)", {"fx": 75, "fy": 105, "brow": 1}),
    ("drool", "よだれ", "休憩", {"fx": -18, "fy": -160, "drool": 1}),
    ("strain", "ぐぬぬ", "", {"fx": 2, "fy": 230, "strain": 1}),
    ("strainHard", "ぐぬぬ!!", "", {"fx": 2, "fy": 230, "strain": 1, "strain2": 1}),
    ("lookRight", "右を見る", "", {"fx": 330, "fy": -10, "rot": 90, "roll": 65}),
    ("sulk", "すねる", "", {"fx": -300, "fy": 5, "rot": -90, "roll": -60, "sulk": 1}),
    ("tear", "なみだ", "2日あいたとき", {"fx": 127, "fy": 130, "rot": 8, "roll": 30, "tear": 1}),
    ("sleepy", "すやすや", "夜", {"fx": 2, "fy": 250, "eyeSleep": 1}),
    ("smug", "にんまり", "続けているとき", {"fx": 2, "fy": 230, "even": 1, "eyeSmug": 1}),
    ("browRaise", "まゆ上げ", "", {"fx": -4, "fy": 220, "even": 1, "browRaise": 1, "muzzle": 1, "earDroop": 1}),
    ("gloom", "ゾーッ", "", {"fx": -4, "fy": 25, "even": 1, "gloom": 1, "sweatDrops": 1, "earWide": 1}),
    ("tearSmall", "うるっ", "", {"fx": 25, "fy": -54, "even": 1, "tearSmall": 1}),
    ("shy", "てれてれ", "", {"fx": 36, "fy": -54, "even": 1, "blush": 1, "wiggle": 1, "earTall": 1}),
    ("notice", "ピクッ", "", {"fx": 14, "fy": -73, "even": 1, "notice": 1}),
    ("sweat", "あせっ", "", {"fx": 40, "fy": -142, "even": 1, "sweat": 1}),
    ("anger", "むかっ", "", {"fx": 25, "fy": -25, "even": 1, "anger": 1}),
    ("smirk", "ふふん", "", {"fx": 50, "fy": -180, "smirk": 1}),
    ("paws", "ほっぺに手", "", {"fx": 2, "fy": 230, "paws": 1}),
    ("munch", "もぐもぐ", "", {"fx": 18, "fy": 75, "munch": 1}),
    ("heart", "ハート", "", {"fx": 77, "fy": -120, "heart": 1}),
    ("sob", "号泣", "", {"fx": 75, "fy": 115, "waterfall": 1, "brow": 1, "chin": 1}),
    ("sparkle", "キラキラ", "", {"fx": 0, "fy": 235, "stars": 1, "earUp": 1}),
    ("cool", "キメッ", "", {"fx": 2, "fy": 235, "shades": 1}),
    ("joy", "うれし泣き", "", {"fx": 10, "fy": -10, "joyTears": 1}),
    ("love", "メロメロ", "", {"fx": 80, "fy": -82, "heartEyes": 1, "earUp": 1, "mouthX": -20, "noseX": -26}),
    ("shiver", "ブルブル", "", {"fx": 2, "fy": 235, "shiver": 1, "eyeSoft": 1}),
    ("calm", "ほっこり", "夕方", {"fx": 2, "fy": 235, "even": 1, "eyeSlant": 1}),
    ("tongue", "べー", "2〜3回タップ", {"fx": -36, "fy": 30, "rot": 13, "even": 1, "earTilt": 1, "tongue": 1}),
]

# アプリ側で特別に描く部品(ここに無いパラメータは DECOS で描く)
BUILTIN = ["even", "earWide", "earTall", "earDroop", "earTilt", "brow", "strain", "strain2", "sulk", "tear", "drool", "eyeSleep", "eyeSmug", "eyeSlant", "eyeSoft", "earUp", "heart", "munch", "mouthX", "noseX"]


# ---------------------------------------------------------------- 書き出し

def params():
    names = set(BUILTIN)
    for d in DECOS:
        names.add(d["param"])
    for _, _, _, v in POSES:
        names.update(k for k in v if k not in ("fx", "fy", "rot", "roll"))
    return sorted(names)


def write_js():
    spec = {"eyes": {"base": EYES["base"], "morphs": EYES["morphs"], "hiddenBy": EYES["hiddenBy"]},
            "mouth": {"base": MOUTH["base"], "morphs": MOUTH["morphs"]},
            "ears": EARS, "earShapes": EAR_SHAPES, "body": BODY, "decos": DECOS, "params": params(),
            "poses": [{"id": i, "label": l, "sub": s, "v": v} for i, l, s, v in POSES]}
    text = "// tools/dog_spec.py から自動で作ったファイル。直接書き換えない。\nwindow.DOG_SPEC = " + json.dumps(spec, ensure_ascii=False, separators=(",", ":")) + ";\n"
    (ROOT / "prototype" / "wanko_spec.js").write_text(text, encoding="utf-8")


def sw_pts(pts):
    return "[" + ",".join(f"p({x:g},{y:g})" for x, y in pts) + "]"


def sw_color(c):
    if c is None:
        return "nil"
    if c in (INK, FUR):
        return f'"{c}"'
    return f'"{c}"'


def write_swift():
    L = ["// tools/dog_spec.py から自動で作ったファイル。直接書き換えない。", "import CoreGraphics", "",
         "private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }", "",
         "/// 表情(tools/dog_spec.py の POSES)",
         "enum DogExpression: String, CaseIterable, Equatable {"]
    for i, l, s, _ in POSES:
        L.append(f"    case {i}  // {l}{('(' + s + ')') if s else ''}")
    L += ["", "    var label: String {", "        switch self {"]
    for i, l, _, _ in POSES:
        L.append(f'        case .{i}: return "{l}"')
    L += ["        }", "    }", "", "    var values: [String: Double] {", "        switch self {"]
    for i, _, _, v in POSES:
        body = ", ".join(f'"{k}": {float(val):g}' for k, val in v.items())
        L.append(f"        case .{i}: return [{body}]")
    L += ["        }", "    }", "}", "",
          "struct DogDecoShape { let pts: [CGPoint]; let fill: String?; let stroke: String?; let width: Double; let closed: Bool }",
          "struct DogDeco { let param: String; let onFace: Bool; let under: Bool; let spin: Double; let shake: Double; let shapes: [DogDecoShape] }", "",
          "enum DogSpec {",
          f"    static let params: [String] = {json.dumps(params(), ensure_ascii=False)}",
          f"    static let eyesHiddenBy: [String] = {json.dumps(EYES['hiddenBy'])}",
          f"    static let eyeL: [CGPoint] = {sw_pts(EYES['base']['L'])}",
          f"    static let eyeR: [CGPoint] = {sw_pts(EYES['base']['R'])}",
          "    static let eyeMorphs: [(String, [CGPoint], [CGPoint])] = ["]
    for name, s in EYES["morphs"]:
        L.append(f'        ("{name}", {sw_pts(s["L"])}, {sw_pts(s["R"])}),')
    L += ["    ]",
          f"    static let mouthL: [CGPoint] = {sw_pts(MOUTH['base']['L'])}",
          f"    static let mouthR: [CGPoint] = {sw_pts(MOUTH['base']['R'])}",
          "    static let mouthMorphs: [(String, [CGPoint], [CGPoint])] = ["]
    for name, s in MOUTH["morphs"]:
        L.append(f'        ("{name}", {sw_pts(s["L"])}, {sw_pts(s["R"])}),')
    L += ["    ]",
          f"    static let earDownL: [CGPoint] = {sw_pts(EARS['down']['L'])}",
          f"    static let earDownR: [CGPoint] = {sw_pts(EARS['down']['R'])}",
          f"    static let earUpL: [CGPoint] = {sw_pts(EARS['up']['L'])}",
          f"    static let earUpR: [CGPoint] = {sw_pts(EARS['up']['R'])}",
          "    static let earShapes: [(String, [CGPoint], [CGPoint])] = ["]
    for name, s in EAR_SHAPES:
        L.append(f'        ("{name}", {sw_pts(s["L"])}, {sw_pts(s["R"])}),')
    L += ["    ]",
          f"    static let body: [CGPoint] = {sw_pts(BODY)}",
          "    static let decos: [DogDeco] = ["]
    for d in DECOS:
        shapes = ", ".join(
            f"DogDecoShape(pts: {sw_pts(s['pts'])}, fill: {sw_color(s['fill'])}, stroke: {sw_color(s['stroke'])}, width: {s['width']}, closed: {'true' if s['closed'] else 'false'})"
            for s in d["shapes"])
        L.append(f'        DogDeco(param: "{d["param"]}", onFace: {"true" if d["space"] == "face" else "false"}, '
                 f'under: {"true" if d["order"] == "under" else "false"}, spin: {d.get("spin", 0)}, shake: {d.get("shake", 0)}, shapes: [{shapes}]),')
    L += ["    ]", "}", ""]
    (ROOT / "Tsumilog" / "DogSpec.swift").write_text("\n".join(L), encoding="utf-8")


if __name__ == "__main__":
    write_js()
    write_swift()
    print(f"表情 {len(POSES)} 個、飾り {len(DECOS)} 個を書き出しました")
