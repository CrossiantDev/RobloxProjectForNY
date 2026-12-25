import os
from PIL import Image, ImageFilter

OUT_DIR = r"C:\ROBLOXPROJECT\assets\map\fbx\reactor_ui"
os.makedirs(OUT_DIR, exist_ok=True)

SOURCES = {
    "valve_wheel": r"C:\Users\User\.gemini\antigravity\brain\595b9641-daf3-41e3-9caf-3f12266f7336\soviet_valve_handwheel_1798213619268.jpg",
    "freq_gauge": r"C:\Users\User\.gemini\antigravity\brain\595b9641-daf3-41e3-9caf-3f12266f7336\soviet_frequency_gauge_dial_1798213616440.jpg",
    "switch_panel_bg": r"C:\Users\User\.gemini\antigravity\brain\595b9641-daf3-41e3-9caf-3f12266f7336\soviet_switchgear_panel_bg_1798213392398.jpg",
    "fuse_cartridge": r"C:\Users\User\.gemini\antigravity\brain\595b9641-daf3-41e3-9caf-3f12266f7336\soviet_pn2_fuse_1798213388549.jpg",
}


def key_black_background(img: Image.Image, lo: int = 12, hi: int = 34) -> Image.Image:
    rgba = img.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    for y in range(h):
        for x in range(w):
            r, g, b, _ = px[x, y]
            lum = max(r, g, b)
            if lum <= lo:
                px[x, y] = (r, g, b, 0)
            elif lum < hi:
                a = int(255 * (lum - lo) / (hi - lo))
                px[x, y] = (r, g, b, a)
            else:
                px[x, y] = (r, g, b, 255)
    # Soften just the outer edge without eating interior shadows via flood-fill from border
    alpha = rgba.split()[3]
    # Flood-fill exterior mask from (0,0) and corners so dark center metal/nut stays opaque!
    ext = Image.new("L", (w, h), 0)
    epx = ext.load()
    apx = alpha.load()
    stack = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
    # Also seed outer edges
    for x in range(w):
        stack.append((x, 0))
        stack.append((x, h - 1))
    for y in range(h):
        stack.append((0, y))
        stack.append((w - 1, y))
    visited = set()
    while stack:
        cx, cy = stack.pop()
        if (cx, cy) in visited or cx < 0 or cy < 0 or cx >= w or cy >= h:
            continue
        visited.add((cx, cy))
        if apx[cx, cy] < 160:
            epx[cx, cy] = 255
            stack.append((cx + 1, cy))
            stack.append((cx - 1, cy))
            stack.append((cx, cy + 1))
            stack.append((cx, cy - 1))

    # Any pixel NOT reachable from border (exterior) stays fully opaque (255)!
    out_px = rgba.load()
    for y in range(h):
        for x in range(w):
            if epx[x, y] == 0:
                r, g, b, _ = out_px[x, y]
                out_px[x, y] = (r, g, b, 255)
    # Slight smooth on alpha for clean edges
    a_smooth = rgba.split()[3].filter(ImageFilter.GaussianBlur(0.6))
    rgba.putalpha(a_smooth)
    return rgba


def process_all():
    for name, src_path in SOURCES.items():
        img = Image.open(src_path).resize((512, 512), Image.Resampling.LANCZOS)
        if name == "switch_panel_bg":
            out = img.convert("RGBA")
        elif name == "valve_wheel":
            # Also hollow out inner dark spoke cutouts by keying black anywhere!
            rgba = img.convert("RGBA")
            px = rgba.load()
            w, h = rgba.size
            for y in range(h):
                for x in range(w):
                    r, g, b, _ = px[x, y]
                    lum = max(r, g, b)
                    if lum <= 9:
                        px[x, y] = (r, g, b, 0)
                    elif lum < 24:
                        a = int(255 * (lum - 9) / 15)
                        px[x, y] = (r, g, b, a)
                    else:
                        px[x, y] = (r, g, b, 255)
            out = rgba
        else:
            out = key_black_background(img, lo=10, hi=30)
        dst = os.path.join(OUT_DIR, f"{name}.png")
        out.save(dst, "PNG")
        print(f"Saved {dst} ({os.path.getsize(dst)} bytes)")


if __name__ == "__main__":
    process_all()
