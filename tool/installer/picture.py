#!/usr/bin/env python3
"""The picture behind the two icons in the Mac's disk window: mac.png and mac@2x.png (needs Pillow). Run after a change of its words."""
import os
from PIL import Image, ImageDraw, ImageFont
H = os.path.dirname(os.path.abspath(__file__))
F = H + '/../../app/assets/fonts/'
S, W, T = 4, 640, 500  # drawn four times as large
i = Image.new('RGB', (W * S, T * S), '#0B0B0E'); d = ImageDraw.Draw(i)
def words(y, text, font, size, colour, weight):
    f = ImageFont.truetype(F + font, size * S); f.set_variation_by_axes([size if font == 'Inter.ttf' else weight, weight][-len(f.get_variation_axes()):])
    d.text((W * S / 2, y * S), text, font=f, fill=colour, anchor='mm')
words(54, 'Drag OWO Splitter into Applications', 'SpaceGrotesk.ttf', 25, '#F4F4EF', 700)
# An arrow from one to the other.
d.line([(272 * S, 190 * S), (362 * S, 190 * S)], fill='#D2FF3A', width=7 * S)
d.line([(340 * S, 166 * S), (364 * S, 190 * S), (340 * S, 214 * S)], fill='#D2FF3A', width=7 * S, joint='curve')
for x, y in [(272, 190), (340, 166), (340, 214), (364, 190)]: d.ellipse([(x - 3.5) * S, (y - 3.5) * S, (x + 3.5) * S, (y + 3.5) * S], fill='#D2FF3A')
# Finder writes the names black or white, as the Mac is set: both can be read on this grey.
for x in (170, 470): d.rounded_rectangle([(x - 68) * S, 253 * S, (x + 68) * S, 279 * S], 13 * S, fill='#7C7C8A')
words(318, 'The first time, your Mac says that it could not check the app.', 'Inter.ttf', 13, '#B4B4BE', 500)
words(340, 'Then: System Settings, Privacy & Security, Open Anyway. Only once.', 'Inter.ttf', 13, '#B4B4BE', 500)
i.resize((W, T), Image.LANCZOS).save(H + '/mac.png', optimize=True)
i.resize((W * 2, T * 2), Image.LANCZOS).save(H + '/mac@2x.png', optimize=True)
