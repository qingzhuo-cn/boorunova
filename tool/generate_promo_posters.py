from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps
import os, math

W, H = 1080, 1440
ICON = r"C:\Users\qingz\Desktop\boorunova\android\app\src\main\res\mipmap-xxxhdpi\ic_launcher.png"
OUT_DIR = r"C:\Users\qingz\Desktop"

FONT_BOLD = r"C:\Windows\Fonts\msyhbd.ttc"
FONT_NORMAL = r"C:\Windows\Fonts\msyh.ttc"
FONT_LIGHT = r"C:\Windows\Fonts\msyhl.ttc"


def font(path, size):
    return ImageFont.truetype(path, size)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient(top, bottom):
    img = Image.new("RGB", (W, H))
    px = img.load()
    for y in range(H):
        t = y / (H - 1)
        c = lerp(top, bottom, t)
        for x in range(W):
            # 轻微横向渐变，避免纯竖条
            tx = x / (W - 1)
            c2 = (
                min(255, int(c[0] + 8 * tx)),
                min(255, int(c[1] + 4 * tx)),
                min(255, int(c[2] + 18 * tx)),
            )
            px[x, y] = c2
    return img


def add_glow(img, center, radius, color, alpha=80):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x, y = center
    for r in range(radius, 0, -8):
        a = int(alpha * (r / radius) ** 2)
        d.ellipse((x - r, y - r, x + r, y + r), fill=(*color, a))
    layer = layer.filter(ImageFilter.GaussianBlur(18))
    return Image.alpha_composite(img.convert("RGBA"), layer)


def rounded_card(img, box, radius=32, fill=(255, 255, 255, 18), outline=(255, 255, 255, 38), width=2):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)
    return Image.alpha_composite(img.convert("RGBA"), layer)


def check_row(draw, x, y, text, color, max_width):
    # 圆点 + 勾
    r = 19
    draw.ellipse((x, y - 12, x + 2 * r, y + 12 + r - r), fill=(*color, 34), outline=(*color, 180), width=2)
    draw.line((x + 10, y + 1, x + 16, y + 8), fill=color, width=4)
    draw.line((x + 16, y + 8, x + 28, y - 7), fill=color, width=4)
    draw.text((x + 52, y - 20), text, font=font(FONT_NORMAL, 34), fill=(255, 255, 255, 238))


def badge(draw, x, y, text, color, fg=(255, 255, 255, 255)):
    f = font(FONT_BOLD, 24)
    box = draw.textbbox((0, 0), text, font=f)
    w = box[2] - box[0] + 36
    h = 48
    draw.rounded_rectangle((x, y, x + w, y + h), radius=24, fill=(*color, 230))
    draw.text((x + 18, y + 10), text, font=f, fill=fg)


def make_poster(name, tier, subtitle, accent, accent2, features, badge_text, icon_path):
    img = gradient((10, 16, 38), (34, 16, 66)).convert("RGBA")
    img = add_glow(img, (880, 210), 330, accent, 95)
    img = add_glow(img, (110, 1180), 360, accent2, 65)

    # 细网格
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for x in range(0, W, 54):
        d.line((x, 0, x, H), fill=(255, 255, 255, 7), width=1)
    for y in range(0, H, 54):
        d.line((0, y, W, y), fill=(255, 255, 255, 7), width=1)
    img = Image.alpha_composite(img, layer)

    # 顶部品牌
    d = ImageDraw.Draw(img)
    icon = Image.open(icon_path).convert("RGBA")
    icon = ImageOps.fit(icon, (92, 92), method=Image.LANCZOS)
    mask = Image.new("L", (92, 92), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, 92, 92), radius=26, fill=255)
    img.paste(icon, (64, 62), mask)
    d.text((178, 72), "BooruNova", font=font(FONT_BOLD, 42), fill=(255, 255, 255, 246))
    d.text((180, 121), "LOCAL-FIRST BOORU CLIENT", font=font(FONT_NORMAL, 19), fill=(255, 255, 255, 130))
    badge(d, 760, 72, badge_text, accent2)

    # 标题
    d.text((64, 230), tier, font=font(FONT_BOLD, 142), fill=(255, 255, 255, 255))
    d.text((70, 390), subtitle, font=font(FONT_BOLD, 40), fill=(*accent, 255))
    d.text((70, 456), "爱发电 · 按月订阅", font=font(FONT_NORMAL, 28), fill=(255, 255, 255, 165))

    # 发光分隔线
    line_y = 530
    d.rounded_rectangle((70, line_y, 1010, line_y + 2), radius=1, fill=(*accent, 180))

    # 权益卡片
    card_box = (54, 590, 1026, 1200)
    img = rounded_card(img, card_box, radius=34, fill=(255, 255, 255, 16), outline=(255, 255, 255, 34), width=2)
    d = ImageDraw.Draw(img)
    d.text((86, 622), "订阅权益", font=font(FONT_BOLD, 30), fill=(255, 255, 255, 220))
    d.text((86, 666), "按月获得，随时调整或取消", font=font(FONT_NORMAL, 22), fill=(255, 255, 255, 120))
    y = 740
    for text in features:
        check_row(d, 88, y, text, accent2, 850)
        y += 72

    # 底部说明
    d.text((70, 1250), "订阅用于覆盖服务器、验证与持续服务成本", font=font(FONT_NORMAL, 23), fill=(255, 255, 255, 140))
    d.text((70, 1300), "BooruNova · 数据默认留在本机 · 不要求登录", font=font(FONT_LIGHT, 20), fill=(255, 255, 255, 100))
    d.text((70, 1350), "完成验证后即可解锁对应档位", font=font(FONT_NORMAL, 19), fill=(*accent, 210))

    out = os.path.join(OUT_DIR, name)
    img.convert("RGB").save(out, quality=95)
    print(out)


make_poster(
    "BooruNova-Pro-宣传图.png",
    "PRO",
    "进阶浏览，一步到位",
    (124, 92, 255),
    (93, 211, 255),
    [
        "DoH 直连 / 自定义解析",
        "Tag 翻译与术语库",
        "探索、图集增强",
        "视频下载",
        "批量下载",
        "高级标签工作流",
    ],
    "进阶",
    ICON,
)

make_poster(
    "BooruNova-Plus-宣传图.png",
    "PLUS",
    "旗舰效率，多站聚合",
    (255, 193, 92),
    (255, 126, 182),
    [
        "包含 Pro 全部功能",
        "聚合搜索，多站一次查",
        "强下载内核",
        "后台下载队列",
        "自动 / 加密备份",
        "标签订阅提醒",
    ],
    "旗舰",
    ICON,
)
