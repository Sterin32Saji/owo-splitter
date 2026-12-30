#!/usr/bin/env python3
"""The icons of the Mac and Windows apps, and the one in the menu on Linux, drawn from app/assets/icon/app_icon.png (needs Pillow).
Run after the logo changes, then `flutter test` in app/: a test holds that no icon of the Flutter template comes back."""
import os
from PIL import Image, ImageDraw
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../app/')
logo = Image.open(A + 'assets/icon/app_icon.png').convert('RGBA')

def tile(size, fill):
    """The logo on a rounded tile that takes [fill] of the width; closer in where the picture is tiny."""
    near = 70 if size <= 32 else 0
    big = 2048
    side = round(big * fill)
    pic = logo.crop((near, near, 1024 - near, 1024 - near)).resize((side, side), Image.LANCZOS)
    mask = Image.new('L', (side, side), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, side - 1, side - 1), round(side * 0.2246), fill=255)
    out = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    out.paste(pic, ((big - side) // 2,) * 2, mask)
    return out.resize((size, size), Image.LANCZOS)

for s in (16, 32, 64, 128, 256, 512, 1024):  # Apple's grid: 824 of 1024 points
    tile(s, 824 / 1024).save(f'{A}macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_{s}.png', optimize=True)
tile(256, 0.94).save(A + 'linux/icon.png', optimize=True)  # the menu of the desktop
w = [tile(s, 1.0) for s in (256, 128, 64, 48, 32, 24, 16)]
w[0].save(A + 'windows/runner/resources/app_icon.ico', append_images=w[1:], sizes=[i.size for i in w], bitmap_format='bmp')
