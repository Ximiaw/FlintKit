"""咔哒蒸汽社原创矢量画稿和 DST 资源编译器。重绘需要 Python 3 和 pycairo。"""
from math import cos, sin, pi
from pathlib import Path
from random import Random
from struct import pack
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import cairo

ROOT = Path(__file__).resolve().parents[1] / 'examples/automation'
INK, SHADE, IRON, EDGE = '231b1b', '413036', '5b5653', 'b0ac91'
RUST, COPPER, GOLD, LIGHT = '703827', 'b86235', 'e4a453', 'ffdf93'
WOOD, BARK, CLOTH, TEAL = '95603a', '553124', 'ded09c', '538c80'
TAU = 2*pi


class Pen:
    def __init__(self, ctx):
        self.c = ctx
        self.rng = Random(326)
        ctx.set_line_join(cairo.LINE_JOIN_ROUND)
        ctx.set_line_cap(cairo.LINE_CAP_ROUND)

    def color(self, color):
        self.c.set_source_rgba(*(v/255 for v in bytes.fromhex(color)))

    def path(self, points, fill=None, width=5, line=INK):
        c = self.c
        c.new_path()
        for i, pt in enumerate(points):
            if not i:
                c.move_to(*pt)
            elif len(pt) == 6:
                c.curve_to(*pt)
            else:
                c.line_to(*pt)
        if fill:
            c.close_path()
            self.color(fill)
            c.fill_preserve()
        self.color(line)
        c.set_line_width(width)
        c.stroke()

    def ring(self, x, y, r, fill, width=4, ry=None, tilt=0, line=INK):
        c = self.c
        c.save()
        c.translate(x, y)
        c.rotate(tilt)
        c.scale(r, ry or r)
        c.new_sub_path()
        c.arc(0, 0, 1, 0, TAU)
        c.restore()
        self.color(fill)
        c.fill_preserve()
        self.color(line)
        c.set_line_width(width)
        c.stroke()

    def bolt(self, x, y, r=6):
        self.ring(x, y, r, IRON, 2.5)
        self.ring(x-1, y-2, r*.48, EDGE, 0)

    def hatch(self, x, y, n, length, line=INK):
        for i in range(n):
            dx = x + i*4.3
            h = length*self.rng.uniform(.4, 1.25)
            self.path([(dx, y), (dx+h*.58, y-h)], None, self.rng.uniform(.9, 2.4), line)

    def plank(self, x, y, length, height, angle=0):
        c = self.c
        c.save()
        c.translate(x, y)
        c.rotate(angle)
        l, h = length, height
        self.path([(0, 0), (l-2, 1), (l, h*.35), (l-13, h*.47), (l-1, h*.52),
                   (l-3, h), (.56*l, h-2), (3, h+2)], WOOD)
        self.path([(3, h*.6), (.32*l, h*.64), (.6*l, h*.4), (.4*l, h*.73), (l-5, h*.68),
                   (l-4, h-1), (5, h)], BARK, 0)
        self.path([(5, 4), (.4*l, 3), (.74*l, 5)], None, 2.6, GOLD)
        for i in range(4):
            tx, ty = self.rng.uniform(6, .72*l), self.rng.uniform(5, h-2)
            self.path([(tx, ty), (tx+l*.24, ty-2)], None, 1.7, BARK)
        self.ring(.37*l, h*.4, 7, BARK, 1, 2.5)
        self.bolt(11, .45*h, 4)
        self.bolt(l-15, .45*h, 4)
        c.restore()

    def pipe(self, x, y, angle=0, length=95):
        c = self.c
        c.save()
        c.translate(x, y)
        c.rotate(angle)
        h = -length
        self.path([(-16, 0), (-19, h), (17, h), (19, 0)], IRON)
        self.path([(-12, -5), (-14, h+4), (-6, h+5), (-10, -4)], EDGE, 0)
        self.path([(5, -4), (9, h+6), (16, h+6), (17, 0)], SHADE, 1)
        for a in (h, h+length*.63):
            self.path([(-25, a-1), (24, a-3), (23, a+12), (-24, a+14)], COPPER, 4)
            self.path([(-21, a+3), (6, a+2)], None, 3, GOLD)
            self.bolt(14, a+5, 3)
        self.ring(0, h-2, 24, INK, 3, 6, -.04)
        c.restore()

    def dial(self, x, y, r):
        self.ring(x, y, r+5, RUST)
        self.ring(x-2, y-2, r, CLOTH, 3)
        for i in range(9):
            a = (i-4)*.43
            self.path([(x+sin(a)*r*t, y-cos(a)*r*t) for t in (.67, .89)], None, 2.5)
        self.path([(x-3, y), (x+r*.5, y-r*.72), (x+3, y+1), (x-4, y+8)], RUST, 2)
        self.ring(x, y, 4, INK, 1)

    def vessel(self, x, y, w, h, color=COPPER):
        c = self.c
        c.save()
        c.translate(x, y)
        c.scale(w/200, h/200)
        self.path([(-87, 175), (-115, 106, -98, 16, -53, 8),
                   (-24, -5, 50, -6, 67, 19), (104, 49, 107, 135, 85, 175),
                   (71, 202, -66, 206, -87, 175)], color, 7)
        self.path([(52, 13), (96, 85, 51, 169, 0, 174), (-85, 177),
                   (-40, 204, 66, 198, 82, 174), (109, 126, 94, 23, 52, 13)], RUST, 0)
        self.path([(-83, 93), (-82, 31, -49, 13, -16, 12),
                   (-53, 26, -56, 57, -83, 93)], GOLD, 0)
        self.path([(-72, 47), (-66, 31, -40, 20, -37, 20)], None, 4, LIGHT)
        for yy in (61, 152):
            self.path([(-98, yy-8), (-48, yy+6, 53, yy+4, 96, yy-9),
                       (98, yy+10), (62, yy+23, -52, yy+25, -98, yy+9)], IRON, 4)
            self.path([(-90, yy-2), (-37, yy+8), (12, yy+5)], None, 2, EDGE)
            for xx in (-83, -47, 44, 82):
                self.bolt(xx, yy+10-abs(xx)*.08, 4)
        self.hatch(52, 138, 7, 28)
        self.hatch(-92, 141, 5, 16)
        c.restore()

    def body(self, key):
        # 足架、手刻的承重木梁和软阴影
        self.ring(180, 356, 147, '20151864', 0, 25)
        self.ring(170, 350, 117, '2015186a', 0, 19)
        for x, tilt in ((81, .14), (260, -.17)):
            self.plank(x, 302, 43, 63, tilt)
        self.plank(51, 298, 254, 44, .021)
        self.plank(44, 279, 265, 29, -.032)
        if key == 'boiler':
            self.pipe(232, 157, -.11, 119)
            self.pipe(276, 230, .3, 113)
            self.pipe(101, 205, -.32)
            self.vessel(179, 97, 211, 204)
            self.dial(157, 127, 36)
            self.ring(151, 233, 57, SHADE, 6, 51)
            self.ring(151, 235, 44, INK, 4, 39)
            self.path([(116, 248), (126, 230), (133, 237), (143, 203), (156, 227),
                       (170, 213), (185, 250), (155, 266)], COPPER, 2)
            for i in range(4):
                self.path([(126+i*16, 210), (131+i*16, 265)], None, 6)
            self.hatch(205, 151, 7, 25, RUST)
        elif key == 'wind':
            self.plank(132, 108, 212, 43, 1.81)
            self.plank(214, 103, 212, 46, 1.28)
            self.plank(100, 286, 179, 27, -.56)
            self.plank(106, 183, 171, 27, .53)
            self.vessel(172, 217, 124, 103, TEAL)
            self.dial(166, 273, 22)
        elif key == 'drill':
            self.plank(120, 64, 251, 34, 1.79)
            self.plank(245, 54, 246, 38, 1.3)
            self.pipe(180, 209, .01, 149)
            self.plank(89, 69, 181, 30, -.075)
            self.path([(137, 204), (224, 197), (176, 335)], IRON, 6)
            for i in range(5):
                w, y = 50-8*i, 203+i*25
                self.path([(175-w, y+12), (183+w, y-16), (180+w, y), (178-w, y+26)], EDGE, 4)
            self.vessel(178, 98, 149, 116)
            self.dial(125, 141, 20)
        elif key == 'kiln':
            self.pipe(145, 152, -.19, 112)
            self.pipe(227, 169, .24, 91)
            self.vessel(183, 105, 231, 211, RUST)
            for row in range(4):
                y, w = 165+row*37, 90+min(row, 2)*10
                for i in range(4):
                    x = 180-w+i*w*.5
                    self.path([(x, y-2), (x+w*.5, y), (x+w*.5-3, y+32),
                               (x+1, y+34)], [IRON, WOOD, SHADE][(i+row)%3], 4)
                    self.hatch(x+6, y+30, 4, 13)
            self.path([(109, 305), (91, 166, 240, 152, 236, 303)], COPPER, 7)
            self.path([(125, 300), (115, 190, 226, 188, 219, 302)], INK, 4)
            self.path([(133, 291), (132, 260), (154, 272), (164, 224), (181, 269),
                       (201, 244), (212, 295)], COPPER, 2)
            self.path([(149, 289), (171, 255), (188, 292)], LIGHT, 1, GOLD)
            self.dial(152, 157, 27)
        elif key == 'mill':
            self.pipe(256, 194, .24)
            self.plank(102, 70, 234, 39, 1.67)
            self.plank(226, 60, 235, 34, 1.45)
            self.plank(68, 72, 211, 48, -.057)
            self.plank(59, 158, 218, 43, .025)
            self.vessel(172, 199, 165, 106, TEAL)
            for x in range(97, 244, 25):
                self.path([(x, 201), (x+24, 201), (x+8, 222)], EDGE, 3)
            self.plank(31, 244, 176, 35, -.08)
            self.ring(63, 256, 29, WOOD, 5, 36)
            self.ring(61, 253, 21, GOLD, 2, 28)
            self.ring(62, 253, 11, WOOD, 2, 17)
            self.path([(50, 227), (59, 246), (60, 233)], None, 3)
        elif key == 'lathe':
            for x, a in ((96, -.24), (251, .16)):
                self.pipe(x, 202, a, 100)
                self.ring(x+sin(a)*99, 92, 22, TEAL, 5, 36)
                self.ring(x+sin(a)*99-6, 80, 5, CLOTH, 1, 11)
            self.vessel(180, 146, 218, 166, TEAL)
            self.dial(177, 146, 41)
            self.plank(61, 230, 166, 32, .09)
            self.path([(151, 189), (193, 189), (185, 223), (173, 237), (163, 219)], EDGE)
            self.ring(98, 203, 14, LIGHT, 4)
        elif key == 'reaper':
            self.pipe(215, 222, .48, 116)
            self.vessel(194, 146, 169, 143, TEAL)
            self.dial(191, 162, 23)
            for x, a in ((139, -1), (150, -.49)):
                self.plank(x, 219, 169, 24, a-1.57)
            self.path([(78, 167), (7, 118, 63, 55, 172, 34),
                       (84, 87, 78, 93, 108, 141)], EDGE, 6)
            self.path([(93, 128), (130, 66, 218, 81, 249, 112),
                       (158, 92, 140, 164, 103, 163)], IRON, 6)
            self.path([(58, 117), (57, 91, 116, 55, 150, 45)], None, 4, LIGHT)
            self.bolt(91, 146, 13)
            for i in range(7):
                x = 67+i*28
                self.path([(x, 285), (x+24, 281), (x-6, 322)], EDGE, 4)

    def rotor(self, wind):
        c = self.c
        if wind:
            for i in range(4):
                c.save()
                c.rotate(i*pi/2+.14)
                self.path([(4, -17), (2, -139), (61, -124), (47, -95), (52, -79),
                           (33, -86), (46, -72), (35, -38)], CLOTH, 5)
                self.path([(7, -127), (54, -111), (50, -102), (7, -118)], RUST, 1)
                self.plank(-7, -7, 139, 14, -pi/2)
                self.hatch(13, -62, 5, 25, WOOD)
                c.restore()
        else:
            pts = []
            for i in range(11):
                for t, r in ((0, 48), (.12, 60), (.54, 60), (.65, 48)):
                    a = (i+t)*TAU/11
                    pts.append((r*cos(a), r*sin(a)))
            self.path(pts, GOLD, 5)
            self.ring(0, 0, 39, RUST, 4)
            self.ring(0, 0, 32, SHADE, 3)
            for i in range(5):
                c.save()
                c.rotate(i*TAU/5)
                self.path([(-5, 0), (-7, -41), (5, -40), (4, 0)], COPPER, 2)
                self.bolt(0, -42, 4)
                c.restore()
        self.ring(0, 0, 24, COPPER, 5)
        self.bolt(0, 0, 15)
        self.path([(-6, 8), (7, -8)], None, 4)


# 坐标以机身画布左上角为原点，转轴独立于机身，落地线 y=350。
PIVOTS = {'boiler': (250, 241, .76), 'mill': (233, 215, .94), 'reaper': (146, 232, .86),
          'drill': (229, 165, .79), 'kiln': (254, 178, .62), 'lathe': (248, 247, .86),
          'wind': (178, 159, 1)}


def model(c, key, angle=0):
    Pen(c).body(key)
    x, y, scale = PIVOTS[key]
    c.save()
    c.translate(x, y)
    c.scale(scale, scale)
    c.rotate(angle)
    Pen(c).rotor(key == 'wind')
    c.restore()


def texture(w, h, paint):
    # KTEX RGBA8，预乘透明度。每一级直接光栅化，行起点在左下角。
    header, pixels = bytearray(), bytearray()
    levels = max(w, h).bit_length()
    for level in range(levels):
        width, height = max(w >> level, 1), max(h >> level, 1)
        surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, width, height)
        c = cairo.Context(surface)
        c.translate(0, height)
        c.scale(width/w, -height/h)
        paint(c)
        raw = bytearray(surface.get_data())
        raw[0::4], raw[2::4] = raw[2::4], raw[0::4]
        header += pack('<HHHI', width, height, width*4, len(raw))
        pixels += raw
    return b'KTEX' + pack('<I', 0xfffc0240 | levels << 13) + header + pixels


def name_id(name):
    n = 0
    for b in name.lower().encode():
        n = (n*65599 + b) & 0xffffffff
    return n


def string(name):
    return pack('<I', len(name)) + name.encode()


def names(items):
    return pack('<I', len(items)) + b''.join(pack('<I', name_id(k)) + string(k) for k in items)


def machine(key):
    name = 'fk_steam_' + key
    wind = key == 'wind'
    width, height = (1024 if wind else 512), 512
    side = 304 if wind else 132
    def draw(c):
        Pen(c).body(key)
        c.translate(372 + side/2, 10 + side/2)
        Pen(c).rotor(wind)
    symbols = {'case': (0, 0, 360, 400), 'wheel': (372, 10, side, side)}
    build = b'BILD' + pack('<III', 6, 2, 2) + string(name) + pack('<I', 1) + string('atlas-0.tex')
    vertices = b''
    for symbol in sorted(symbols, key=name_id):
        x, y, w, h = symbols[symbol]
        build += pack('<4I4f2I', name_id(symbol), 1, 0, 1, 0, 0, w, h, len(vertices)//24, 6)
        for i, j in [(0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1)]:
            vertices += pack('<6f', (i-.5)*w, (j-.5)*h, 0, (x+i*w)/width, 1-(y+j*h)/height, 0)
    build += pack('<I', 12) + vertices + names(symbols)
    frames = 60 if wind else 36
    anim = b'ANIM' + pack('<5I', 4, (frames+1)*2, frames+1, 0, 2)
    for state, count in [('idle', 1), ('work', frames)]:
        anim += string(state) + pack('<BIfI', 255, name_id(name), 30, count)
        for i in range(count):
            angle = i*TAU/count
            x, y, scale = PIVOTS[key]
            a, b = cos(angle)*scale, sin(angle)*scale
            anim += pack('<4fII', 0, -150, 360, 400, 0, 2)
            wheel, body = name_id('wheel'), name_id('case')
            anim += pack('<3I7f', wheel, 0, wheel, a, b, -b, a, x-180, y-350, -5)
            anim += pack('<3I7f', body, 0, body, 1, 0, 0, 1, 0, -150, 0)
    anim += names([name, *symbols])
    with ZipFile(ROOT/'anim'/(name+'.zip'), 'w') as z:
        for f, data in [('anim.bin', anim), ('build.bin', build), ('atlas-0.tex', texture(width, height, draw))]:
            z.writestr(ZipInfo(f), data, compress_type=ZIP_DEFLATED)


def atlas(path, tiles, cols, rows):
    def draw(c):
        for i, key in enumerate(tiles.values()):
            c.save()
            c.translate(i % cols*128+3, i//cols*128+1)
            c.scale(.337, .337)
            model(c, key)
            c.restore()
    path.with_suffix('.tex').write_bytes(texture(128*cols, 128*rows, draw))
    xml = [f'<Atlas><Texture filename="{path.name}.tex" /><Elements>']
    for i, key in enumerate(tiles):
        x, y = i % cols, i//cols
        xml.append(f'    <Element name="{key}.tex" u1="{x/cols}" u2="{(x+1)/cols}" '
                   f'v1="{1-(y+1)/rows}" v2="{1-y/rows}" />')
    path.with_suffix('.xml').write_text('\n'.join(xml)+ '\n</Elements></Atlas>\n')


if __name__ == '__main__':
    for key in PIVOTS:
        machine(key)
    atlas(ROOT/'images/fk_steam', {'fk_steam_'+k: k for k in PIVOTS}, 4, 2)
    atlas(ROOT/'modicon', {'modicon': 'boiler'}, 1, 1)
    sheet = cairo.ImageSurface(cairo.FORMAT_ARGB32, 1400, 800)
    c = cairo.Context(sheet)
    c.set_source_rgb(.84, .76, .6)
    c.paint()
    for i, key in enumerate(PIVOTS):
        c.save()
        c.translate(350*(i % 4) + (175 if i > 3 else 0), 400*(i//4))
        model(c, key)
        c.restore()
    Path('dist').mkdir(exist_ok=True)
    sheet.write_to_png('dist/fk_steam.png')
