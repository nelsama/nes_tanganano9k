"""make_chr.py : test.chr (solid tiles 1-3, sprite 4, ASCII font)"""
from PIL import Image, ImageDraw, ImageFont
f = ImageFont.load_default_imagefont() if hasattr(ImageFont, 'load_default_imagefont') else ImageFont.load_default()
out = bytearray(8192)
out[16:32] = b'\xff'*8 + b'\0'*8
out[32:48] = b'\0'*8 + b'\xff'*8
out[48:64] = b'\xff'*16
out[64:80] = bytes([0x07,0x1f,0x3f,0x7f,0x7f,0xff,0xff,0xff, 0,0,7,15,31,31,63,63])
for c in range(33, 127):
    im = Image.new('1', (8, 12), 0)
    ImageDraw.Draw(im).text((1, 0), chr(c), font=f, fill=1)
    px = im.load()
    for y in range(8):
        v = sum((1 if px[x, y+2] else 0) << (7-x) for x in range(8))
        out[c*16+y] = out[c*16+8+y] = v
open('test.chr', 'wb').write(out)
