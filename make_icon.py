"""从零生成 app 图标（icon.icns）+ 菜单栏图标（PNG）。

设计基于 Remix Icon 的 chat-voice-ai（语音气泡 + AI 星标，用户选定），
源 SVG 在 assets/glyph.svg，由 qlmanage 栅格化后合成：
- Dock 图标 = 白色 squircle 底 + 品牌绿渐变 glyph
- 菜单栏 = 黑色模板图（系统自动适配深浅色）+ 红色录音态
"""
from PIL import Image, ImageDraw, ImageOps
from pathlib import Path
import subprocess
import shutil
import tempfile

HERE = Path(__file__).parent.resolve()
GLYPH_SVG = HERE / "assets" / "glyph.svg"
ICONSET = HERE / "icon.iconset"
RES = HERE / "Resources"

# 品牌色渐变（macOS 蓝）
BRAND_TOP = (10, 132, 255)
BRAND_BOT = (0, 89, 214)


def rasterize_glyph(px: int) -> Image.Image:
    """qlmanage 把 SVG 栅格化成黑色 glyph，返回 RGBA（透明底）

    预处理：把 SVG 里的白色填充统一改黑——qlmanage 的缩略图可能合成在白底上，
    白色 glyph 会变成"白上白"完全提取不到形状。
    """
    svg = GLYPH_SVG.read_text()
    for white in ('#fff"', '#ffffff"', '#FFF"', '#FFFFFF"', 'white"'):
        svg = svg.replace(f'fill="{white[:-1]}"', 'fill="#000"')
    # 去掉根节点固有尺寸（width/height），否则 qlmanage 按固有尺寸（如 24px）渲染不放大
    import re
    svg = re.sub(r'<svg([^>]*?)\swidth="[^"]*"', r'<svg\1', svg, count=1)
    svg = re.sub(r'<svg([^>]*?)\sheight="[^"]*"', r'<svg\1', svg, count=1)
    with tempfile.TemporaryDirectory() as tmp:
        prepared = Path(tmp) / "glyph.svg"
        prepared.write_text(svg)
        subprocess.run(
            ["qlmanage", "-t", "-s", str(px), "-o", tmp, str(prepared)],
            check=True, capture_output=True,
        )
        img = Image.open(Path(tmp) / "glyph.svg.png").convert("RGBA")
    alpha = img.split()[3]
    # 个别情况下 qlmanage 输出白底无 alpha：用亮度反相兜底
    if alpha.getextrema() == (255, 255):
        gray = ImageOps.invert(img.convert("L"))
        alpha = gray.point(lambda v: 255 if v > 60 else 0)
    shape = Image.new("RGBA", img.size, (0, 0, 0, 255))
    shape.putalpha(alpha)
    return shape


def tint(shape: Image.Image, color: tuple) -> Image.Image:
    """单色染色（保留 alpha）"""
    out = Image.new("RGBA", shape.size, color + (255,))
    out.putalpha(shape.split()[3])
    return out


def tint_gradient(shape: Image.Image, top: tuple, bottom: tuple) -> Image.Image:
    """垂直渐变染色（保留 alpha）"""
    w, h = shape.size
    grad = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(grad)
    for y in range(h):
        t = y / h
        d.line([(0, y), (w, y)],
               fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,))
    grad.putalpha(shape.split()[3])
    return grad


def draw_app_icon(size: int, glyph_master: Image.Image) -> Image.Image:
    """Dock 图标：白色 squircle（微渐变增加质感）+ 绿色渐变 glyph"""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    bg_top, bg_bot = (255, 255, 255), (243, 243, 246)
    for y in range(size):
        t = y / size
        d.line([(0, y), (size, y)],
               fill=tuple(int(a + (b - a) * t) for a, b in zip(bg_top, bg_bot)) + (255,))

    radius = int(size * 0.225)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size, size), radius, fill=255)
    rounded = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    rounded.paste(img, (0, 0), mask)

    # 居中绿色渐变 glyph（占画布 62%）
    target = int(size * 0.62)
    glyph = tint_gradient(glyph_master.resize((target, target), Image.LANCZOS),
                          BRAND_TOP, BRAND_BOT)
    rounded.alpha_composite(glyph, ((size - target) // 2, (size - target) // 2))
    return rounded


def main():
    RES.mkdir(exist_ok=True)
    glyph_master = rasterize_glyph(1024)

    # 1. Dock 图标 icns
    if ICONSET.exists():
        shutil.rmtree(ICONSET)
    ICONSET.mkdir()
    pairs = [
        (16, "16x16"), (32, "16x16@2x"),
        (32, "32x32"), (64, "32x32@2x"),
        (128, "128x128"), (256, "128x128@2x"),
        (256, "256x256"), (512, "256x256@2x"),
        (512, "512x512"), (1024, "512x512@2x"),
    ]
    for px, name in pairs:
        draw_app_icon(px, glyph_master).save(ICONSET / f"icon_{name}.png")
    subprocess.run(
        ["iconutil", "-c", "icns", str(ICONSET), "-o", str(RES / "icon.icns")],
        check=True,
    )
    shutil.rmtree(ICONSET)

    # 2. 菜单栏图标（36px = 18pt@2x；模板黑 + 录音红）
    small = glyph_master.resize((36, 36), Image.LANCZOS)
    tint(small, (0, 0, 0)).save(RES / "menubar-idle.png")
    tint(small, (255, 59, 48)).save(RES / "menubar-recording.png")

    print(f"生成完成：{RES}/icon.icns + menubar-idle.png + menubar-recording.png")


if __name__ == "__main__":
    main()
