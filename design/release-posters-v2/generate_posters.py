#!/usr/bin/env python3
"""Build the AGC new-version poster set (1080x1920).

Continues the editorial system of deliverables/appgallery-previews-1080x1920:
same grid, same Songti Black headline, same blue accent and footer rule.
Three deliberate evolutions for the new release:

  1. the headline stays one line, but its closing phrase carries the accent
     colour, so every page lands its emphasis on the same beat;
  2. the page index splits colour (current number blue, series total muted);
  3. one dark spread inverts the whole chrome into the app's night palette
     instead of captioning "dark mode".

Usage: python3 generate_posters.py
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SHOTS = Path("/Users/itxiaobai/Pictures/YouJu_Screencap/YouJuPicture_new/Screencap")
LOGO = Path("/Users/itxiaobai/HarmonyProject1/deliverables/appgallery-previews-1080x1920/source/logo.png")
OUT = Path("/Users/itxiaobai/Pictures/YouJu_Screencap/YouJuPicture_new/Poster")

WIDTH, HEIGHT = 1080, 1920
MARGIN_L, MARGIN_R = 72, 1008
TITLE_Y = 218
CAPSULE = (74, 326, 88, 356)
SUB_X, SUB_Y = 104, 323
PHONE_X, PHONE_Y, PHONE_W = 200, 400, 680
FOOT_RULE_Y = 1854

FONT_SERIF = "/System/Library/Fonts/Supplemental/Songti.ttc"
FONT_SANS = "/System/Library/Fonts/STHeiti Medium.ttc"

LIGHT = {
    "bg": "#FFFFFF",
    "ink": "#111214",
    "accent": "#0055AA",
    "sub": "#0055AA",
    "muted": "#68707A",
    "line": "#E5E6E8",
    "frame": "#FFFFFF",
    "frame_line": "#E5E6E8",
    "shadow": (25, 51, 89, 30),
}

DARK = {
    "bg": "#0A0A0B",
    "ink": "#F5F5F7",
    "accent": "#5FA6FF",
    "sub": "#93BDFF",
    "muted": "#7C7C85",
    "line": "#26262A",
    "frame": "#17171A",
    "frame_line": "#3A3A42",
    "shadow": (0, 0, 0, 120),
}


def font(path: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(path, size=size, index=0)


def serif(size: int) -> ImageFont.FreeTypeFont:
    return font(FONT_SERIF, size)


def sans(size: int) -> ImageFont.FreeTypeFont:
    return font(FONT_SANS, size)


def rounded_mask(size: tuple[int, int], radius: int) -> Image.Image:
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size[0] - 1, size[1] - 1), radius=radius, fill=255
    )
    return mask


def flatten(image: Image.Image, bg: str) -> Image.Image:
    """Composite RGBA captures onto the page colour before scaling."""
    if image.mode == "RGBA":
        canvas = Image.new("RGB", image.size, bg)
        canvas.paste(image, mask=image.getchannel("A"))
        return canvas
    return image.convert("RGB")


def paste_rounded(canvas: Image.Image, image: Image.Image,
                  box: tuple[int, int, int, int], radius: int) -> None:
    x, y, width, height = box
    # Scale exactly once from the original 1320x2848 capture: crop-then-fit
    # softens the small UI labels that carry the feature names.
    resized = image.resize((width, height), Image.Resampling.LANCZOS)
    canvas.paste(resized, (x, y), rounded_mask((width, height), radius))


def draw_soft_shadow(canvas: Image.Image, box: tuple[int, int, int, int],
                     radius: int, colour: tuple[int, int, int, int]) -> None:
    x, y, width, height = box
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    mask = rounded_mask((width, height), radius).filter(ImageFilter.GaussianBlur(24))
    layer.paste(Image.new("RGBA", (width, height), colour), (x, y + 20), mask)
    canvas.alpha_composite(layer)


def draw_phone(canvas: Image.Image, source: Image.Image, tokens: dict) -> None:
    x, y, width = PHONE_X, PHONE_Y, PHONE_W
    inner_width = width - 32
    inner_height = round(inner_width * source.height / source.width)
    height = inner_height + 32

    draw_soft_shadow(canvas, (x, y, width, height), 50, tokens["shadow"])

    frame = Image.new("RGB", (width, height), tokens["frame"])
    paste_rounded(frame, source, (16, 16, inner_width, inner_height), 40)
    ImageDraw.Draw(frame).rounded_rectangle(
        (8, 8, width - 9, height - 9), radius=48, outline=tokens["frame_line"], width=3
    )
    canvas.paste(frame, (x, y), rounded_mask((width, height), 50))


def draw_header(canvas: Image.Image, draw: ImageDraw.ImageDraw,
                tokens: dict, index: str, total: str) -> None:
    logo = flatten(Image.open(LOGO), tokens["bg"]).resize((64, 64), Image.Resampling.LANCZOS)
    canvas.paste(logo, (72, 68), rounded_mask((64, 64), 18))

    draw.text((154, 86), "有据", font=serif(38), fill=tokens["ink"], anchor="lm")
    # Brand lockup stays exactly as the shipped set: the wordmark is not a place
    # to re-typeset, so no extra tracking.
    draw.text((154, 123), "SUBSTANTIATE", font=sans(14), fill=tokens["muted"], anchor="lm")

    # Current number in blue, series total muted: one glance tells the position.
    total_label = f" / {total}"
    total_w = draw.textlength(total_label, font=sans(22))
    draw.text((MARGIN_R, 94), total_label, font=sans(22), fill=tokens["muted"], anchor="rm")
    draw.text((MARGIN_R - total_w, 94), index, font=sans(22), fill=tokens["accent"], anchor="rm")


def draw_title(draw: ImageDraw.ImageDraw, tokens: dict, head: str, tail: str) -> None:
    """Single-line headline; the closing phrase takes the accent colour."""
    size = 78
    squeeze = 0.30
    while size > 58:
        total = draw.textlength(head, font=serif(size)) + draw.textlength(tail, font=serif(size))
        if head and head[-1] in "，。、；：":
            total -= size * squeeze
        if total <= MARGIN_R - MARGIN_L:
            break
        size -= 2

    head_w = draw.textlength(head, font=serif(size))
    # Full-width punctuation leaves a dead half-em before the next glyph; pull
    # the accent phrase back so the line reads as one sentence, not two chunks.
    if head and head[-1] in "，。、；：":
        head_w -= round(size * squeeze)

    draw.text((MARGIN_L, TITLE_Y), head, font=serif(size), fill=tokens["ink"], anchor="la")
    draw.text((MARGIN_L + head_w, TITLE_Y), tail, font=serif(size),
              fill=tokens["accent"], anchor="la")


def draw_sub(draw: ImageDraw.ImageDraw, tokens: dict, text: str) -> None:
    draw.rounded_rectangle(CAPSULE, radius=7, fill=tokens["accent"])
    draw.text((SUB_X, SUB_Y), text, font=sans(30), fill=tokens["sub"], anchor="la")


def draw_footer(draw: ImageDraw.ImageDraw, tokens: dict) -> None:
    draw.line((MARGIN_L, FOOT_RULE_Y, MARGIN_R, FOOT_RULE_Y), fill=tokens["line"], width=2)
    draw.text((MARGIN_L, 1882), "真实经验，有据可循", font=serif(26),
              fill=tokens["ink"], anchor="la")
    draw.text((MARGIN_R, 1884), "鸿蒙原生应用", font=sans(20),
              fill=tokens["muted"], anchor="ra")


def build(page: dict, total: int, index: int) -> Image.Image:
    tokens = DARK if page["theme"] == "dark" else LIGHT
    canvas = Image.new("RGBA", (WIDTH, HEIGHT), tokens["bg"])
    draw = ImageDraw.Draw(canvas)

    draw_header(canvas, draw, tokens, f"{index:02d}", f"{total:02d}")
    draw_title(draw, tokens, page["head"], page["tail"])
    draw_sub(draw, tokens, page["sub"])

    shot = Image.open(SHOTS / page["shot"])
    if page.get("crop"):
        shot = shot.crop(page["crop"])
    draw_phone(canvas, flatten(shot, tokens["bg"]), tokens)

    draw_footer(draw, tokens)
    return canvas.convert("RGB")


PAGES = [
    {
        "stem": "poster-01-publish",
        "theme": "light",
        "head": "想整理就整理，",
        "tail": "不想也行",
        "sub": "发干货交给 AI 排结构，发随记保持原样",
        "shot": "发布页-浅色模式.png",
    },
    {
        "stem": "poster-02-ai",
        "theme": "light",
        "head": "只改表达，",
        "tail": "不改意思",
        "sub": "标题和正文分开润色，勾选后替换",
        "shot": "AI优化预览页-浅色模式.png",
    },
    {
        "stem": "poster-03-detail",
        "theme": "light",
        "head": "一次实测，",
        "tail": "一条看全",
        "sub": "打分、话题、实拍，读完心里有数",
        "shot": "帖子详情页-浅色模式.png",
        # 底部悬浮输入条在截图里与正文半透明叠加，裁掉后按画框比例补正
        "crop": (40, 0, 1280, 2678),
    },
    {
        "stem": "poster-04-discover",
        "theme": "light",
        "head": "先看同城，",
        "tail": "再挑兴趣",
        "sub": "城市、职场、消费、兴趣，分类清楚",
        "shot": "发现圈子页-浅色模式.png",
    },
    {
        "stem": "poster-05-circles",
        "theme": "light",
        "head": "已加入的圈子，",
        "tail": "绕着你转",
        "sub": "今日圈内，谁在更新一眼看到",
        "shot": "圈子页-浅色模式.png",
    },
    {
        "stem": "poster-06-daily",
        "theme": "dark",
        "head": "每天一帖，",
        "tail": "随手换一张",
        "sub": "今日精选，任意方向滑动换下一张",
        "shot": "每日一帖-深色模式.png",
    },
]


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = []
    for i, page in enumerate(PAGES, start=1):
        image = build(page, len(PAGES), i)
        target = OUT / f"{page['stem']}.png"
        image.save(target, format="PNG", optimize=True)
        manifest.append({
            "file": target.name,
            "size": [WIDTH, HEIGHT],
            "theme": page["theme"],
            "headline": page["head"] + page["tail"],
            "source": page["shot"],
            "status": "ready_for_review",
        })
        print("wrote", target.name, image.size, target.stat().st_size)

    (OUT / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()
