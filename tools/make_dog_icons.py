#!/usr/bin/env python3
"""ワンちゃんのアプリアイコン(ホーム画面)を、アプリと同じ形のデータから描く。

    python tools/make_dog_icons.py            # Assets.xcassets のアイコンを書き換える
    python tools/make_dog_icons.py --preview  # 見本だけ prototype/icons/ に書き出す

必要: Pillow(pip install pillow)
"""
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import dog_spec as S  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
CX, CY, R = 630.0, 700.0, 470.0
FUR = (3, 171, 255)
INK = (5, 5, 5)
WATER = (158, 241, 255)
FACE_SCALE = 1.22          # 顔(黒い線)の大きさ。アプリの DogRenderer.faceScale と同じ
SS = 4                       # 4倍で描いて縮める(ふちをなめらかに)
SIZE = 1024
VIEW = (-83.0, -47.0, 1414.0)  # 絵のどこを切り取るか(左, 上, 一辺)。耳まで入れて、少し下に寄せる

# アイコン名 → 表情
ICONS = {
    "AppIcon": "normal",
    "AppIconHappy": "lookUp",
    "AppIconSad": "tear",
    "AppIconFocused": "focus",
    "AppIconRelaxed": "drool",
    "AppIconSleepy": "sleepy",
}


def hexcolor(c):
    if c is None:
        return None
    if c == "ink":
        return INK
    if c == "fur":
        return FUR
    c = c.lstrip("#")
    rgb = tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))
    if len(c) == 8:
        a = int(c[6:8], 16) / 255     # 背景の青に重ねた色にする
        return tuple(round(rgb[i] * a + FUR[i] * (1 - a)) for i in range(3))
    return rgb


def pose(values):
    fx, fy = values.get("fx", 2), values.get("fy", 230)
    pitch = math.asin(max(-0.95, min(0.95, fy / R)))
    yaw = math.asin(max(-0.95, min(0.95, fx / (R * math.cos(pitch)))))
    p = {"yaw": yaw, "pitch": pitch, "rot": values.get("rot", 0), "roll": values.get("roll", 0)}
    for k in S.params():
        p[k] = values.get(k, 0)
    return p


def project(x0, y0, p):
    a, b = x0 * FACE_SCALE / R, y0 * FACE_SCALE / R
    x, y, z = R * math.sin(a) * math.cos(b), R * math.sin(b), R * math.cos(a) * math.cos(b)
    r = math.radians(p["rot"])
    x, y = x * math.cos(r) - y * math.sin(r), x * math.sin(r) + y * math.cos(r)
    cp, sp = math.cos(p["pitch"]), math.sin(p["pitch"])
    y, z = y * cp + z * sp, -y * sp + z * cp
    cy, sy = math.cos(p["yaw"]), math.sin(p["yaw"])
    x, z = x * cy + z * sy, -x * sy + z * cy
    return CX + x, CY + y, z / R


def mix(a, b, t):
    return [[pa[0] + (pb[0] - pa[0]) * t, pa[1] + (pb[1] - pa[1]) * t] for pa, pb in zip(a, b)]


class Painter:
    def __init__(self, transparent=False):
        self.img = Image.new("RGBA", (SIZE * SS, SIZE * SS), (255, 255, 255, 0 if transparent else 255))
        self.d = ImageDraw.Draw(self.img)
        self.k = SIZE * SS / VIEW[2]

    def to_px(self, x, y):
        return ((x - VIEW[0]) * self.k, (y - VIEW[1]) * self.k)

    def poly(self, pts, fill=None, stroke=None, width=0, closed=False):
        px = [self.to_px(x, y) for x, y in pts]
        if len(px) < 2:
            return
        if fill is not None and closed:
            self.d.polygon(px, fill=fill)
        if stroke is not None and width > 0:
            w = max(1, int(width * self.k))
            self.d.line(px + ([px[0]] if closed else []), fill=stroke, width=w, joint="curve")
            r = w / 2
            for x, y in (px[0], px[-1]):
                self.d.ellipse([x - r, y - r, x + r, y + r], fill=stroke)

    def circle(self, x, y, r, fill):
        (a, b), k = self.to_px(x, y), self.k
        self.d.ellipse([a - r * k, b - r * k, a + r * k, b + r * k], fill=fill)

    def face(self, pts, p, **kw):
        out = []
        for x, y in pts:
            X, Y, z = project(x, y, p)
            if z <= 0.04:
                return
            out.append([X, Y])
        self.poly(out, **kw)


NOSE = S.smooth([[-26, 2], [0, -1], [26, 4], [16, 30], [2, 62], [-10, 36], [-26, 2]], 30)
TEAR_LINE = S.smooth([[-186, -66], [-206, -44], [-216, -16], [-206, 2], [-188, 6], [-164, -8], [-142, -34]], 30)
TEAR_FILL = S.smooth([[-186, -66], [-206, -44], [-216, -16], [-206, 2], [-188, 6], [-164, -8], [-142, -34], [-160, -42], [-176, -52], [-186, -66]], 40)
BROWS = [S.line([-6, -160], [-10, -122]), S.line([42, -158], [34, -128])]


def drool(length):
    top = 80

    def L(y):
        return top + (y - top) * length
    return S.smooth([[-4, top], [-2, L(140)], [0, L(200)], [4, L(248)], [14, L(286)], [38, L(298)], [60, L(290)],
                     [70, L(250)], [68, L(196)], [64, L(140)], [60, 100], [28, 104], [-4, top]], 40)


def draw(expression_id, transparent=False):
    values = next(v for i, _, _, v in S.POSES if i == expression_id)
    p = pose(values)
    pt = Painter(transparent)
    # 耳(体の後ろ)
    for side in ("L", "R"):
        ear = mix(S.EARS["down"][side], S.EARS["up"][side], p["earUp"])
        for name, m in S.EAR_SHAPES:
            ear = mix(ear, m[side], p.get(name, 0))
        ear = S.smooth(ear, 30)
        c, s_ = math.cos(math.radians(p["roll"])), math.sin(math.radians(p["roll"]))
        ear = [[CX + (x - CX) * c - (y - CY) * s_, CY + (x - CX) * s_ + (y - CY) * c] for x, y in ear]
        pt.poly(ear, stroke=FUR, width=26)
    pt.poly(S.BODY, fill=FUR, closed=True)

    def decos(on_face, under):
        for d in S.DECOS:
            if (d["space"] == "face") != on_face or (d["order"] == "under") != under or p.get(d["param"], 0) < 0.5:
                continue
            for sh in d["shapes"]:
                kw = dict(fill=hexcolor(sh["fill"]), stroke=hexcolor(sh["stroke"]), width=sh["width"], closed=sh["closed"])
                (pt.face(sh["pts"], p, **kw) if on_face else pt.poly(sh["pts"], **kw))

    decos(False, True)
    decos(True, True)
    eL, eR = S.EYES["base"]["L"], S.EYES["base"]["R"]
    for name, m in S.EYES["morphs"]:
        eL, eR = mix(eL, m["L"], p.get(name, 0)), mix(eR, m["R"], p.get(name, 0))
    mL, mR = S.MOUTH["base"]["L"], S.MOUTH["base"]["R"]
    for name, m in S.MOUTH["morphs"]:
        mL, mR = mix(mL, m["L"], p.get(name, 0)), mix(mR, m["R"], p.get(name, 0))
    if p["drool"] > 0.5:
        pt.face(drool(1), p, fill=WATER, stroke=INK, width=14, closed=True)
    if max(p.get(k, 0) for k in S.EYES["hiddenBy"]) < 0.5:
        pt.face(S.smooth(eL, 12), p, stroke=INK, width=22 + 10 * p["even"])
        pt.face(S.smooth(eR, 12), p, stroke=INK, width=22 + 10 * p["even"])
    if p["tear"] > 0.5:
        pt.face(TEAR_FILL, p, fill=WATER, closed=True)
        pt.face(TEAR_LINE, p, stroke=INK, width=18)
    if p["brow"] > 0.5:
        for b in BROWS:
            pt.face(b, p, stroke=INK, width=18)
    pt.face([[x + p.get("noseX", 0), y] for x, y in NOSE], p, fill=INK, stroke=INK, width=12, closed=True)
    pt.face([[x + p.get("mouthX", 0), y] for x, y in mL], p, stroke=INK, width=22)
    pt.face([[x + p.get("mouthX", 0), y] for x, y in mR], p, stroke=INK, width=22)
    decos(True, False)
    decos(False, False)
    img = pt.img.resize((SIZE, SIZE), Image.LANCZOS)
    return img if transparent else img.convert("RGB")


if __name__ == "__main__":
    preview = "--preview" in sys.argv
    out_dir = ROOT / "prototype" / "icons"
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, expr in ICONS.items():
        img = draw(expr)
        img.save(out_dir / f"{name}.png")
        if not preview:
            img.save(ROOT / "Tsumilog" / "Assets.xcassets" / f"{name}.appiconset" / "AppIcon.png")
    print("書き出しました:", ", ".join(ICONS))
    # ブロック画面のワンちゃん(背景なし・耳まで入るよう広めに)
    VIEW = (-40.0, 60.0, 1340.0)
    shield = ROOT / "TsumilogShield" / "Assets.xcassets" / "ShieldDog.imageset"
    shield.mkdir(parents=True, exist_ok=True)
    draw("tear", transparent=True).resize((360, 360), Image.LANCZOS).save(shield / "ShieldDog.png")
    (shield / "Contents.json").write_text('{"images":[{"idiom":"universal","filename":"ShieldDog.png"}],"info":{"author":"xcode","version":1}}')
    (shield.parent / "Contents.json").write_text('{"info":{"author":"xcode","version":1}}')
