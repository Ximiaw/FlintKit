"""蛾灯守夜人。用墨线分层绘制，编译 DST 的 BILD、ANIM 与图集。"""
import json
from pathlib import Path
from math import sin, cos, pi
from struct import pack
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import cairo
from steam_art import Pen, texture, string, names, name_id, INK

ROOT = Path(__file__).resolve().parents[1]/'examples/vigil'
MOSS, LEAF, LIME = '274039', '507367', 'b8bc79'
WINE, RUST, FIRE, GOLD, SUN = '542837', 'a44b32', 'ed8639', 'ffd072', 'fff1ad'
DARK, ASH, BONE, WHITE = '352632', '7c5950', 'd4ac76', 'ffedc0'
TEAL, ICE = '439c93', 'adf4cf'
KEYS = 'tower flower pollen staff queen grub wick silk heart pie soup seal cocoon wrap'.split()


class Brush(Pen):
    def path(self, points, fill=None, width=5, line=INK):
        # 大轮廓留第二道偏锋。种子固定，避免缩放或重复编译时线条抖动。
        super().path(points, fill, width, line)
        if width >= 3 and len(points) >= 4:
            scratch = [tuple(v + self.rng.uniform(-3.4, 3.4) for v in p) for p in points]
            super().path(scratch, None, 1.2, line)

    def leaf(self, x, y, angle, size, color, tip):
        self.c.save()
        self.c.translate(x, y)
        self.c.rotate(angle)
        self.c.scale(size, size)
        self.path([(0, 0), (-27,-18,-18,-49,7,-78), (5,-54,31,-43,15,-25),
                   (11,-31), (10,-17,8,-6,0,0)], color, 4)
        self.path([(0,-4), (-5,-31), (6,-73), (-1,-38), (11,-44), (0,-31)], tip, 1)
        self.path([(-1,-24), (-12,-39), (0,-29)], INK, 1)
        self.hatch(3,-11,2,9)
        self.c.restore()

    def spark(self, x, y, n, color=SUN):
        self.path([(x,y-n), (x+n*.26,y-2), (x+n*.7,y), (x+2,y+2), (x,y+n),
                   (x-2,y+2), (x-n*.7,y), (x-2,y-2)], color, 1.8)

    def globe(self, x, y, r, lit=True):
        self.ring(x,y,r,WINE,4)
        self.ring(x-1,y-2,r*.84,FIRE if lit else LEAF,2)
        self.ring(x-r*.1,y-r*.21,r*.64,GOLD if lit else TEAL,0)
        self.ring(x-r*.22,y-r*.3,r*.32,SUN if lit else ICE,0)
        self.ring(x-r*.44,y-r*.49,r*.13,WHITE,0)
        self.hatch(x-r*.23,y+r*.82,3,r*.29,WINE)

    def bloom(self, x, y, size):
        self.c.save()
        self.c.translate(x,y)
        self.c.scale(size,size)
        for i in range(6):
            self.leaf(0,0,i*pi/3+.19,.79,WINE,FIRE)
        for i in range(5):
            self.leaf(0,0,i*2*pi/5-.1,.62,FIRE,GOLD)
        self.globe(0,0,21)
        self.c.restore()

    def wing(self, queen):
        # 折翅时绕胸口旋转。上翼的眼斑与下翼的尾突各有自己的轮廓。
        self.path([(2,-5),(83,-4,107,24,78,63),(68,56),(82,86,74,98,63,108),
                   (69,76,40,78,36,57),(28,64),(7,39)],DARK,5)
        self.path([(11,8),(71,5,91,18,72,50),(61,42),(65,66),(48,50),(39,52)],RUST,2)
        self.path([(9,6),(38,23),(52,47),(34,29)],BONE,1)
        self.path([(0,-8),(29,-57,76,-81,116,-84),(110,-69),(119,-71),
                   (104,-43,121,-24,98,-11),(103,-8),(93,19,71,9,56,30),(40,21),(17,27)],
                  DARK,5)
        self.path([(5,-5),(47,-59,91,-64,107,-75),(93,-52),(99,-56),(92,-32,102,-13,75,-5),
                   (45,19),(39,12),(23,20)],LEAF if queen else ASH,2)
        self.path([(5,-5),(48,-57,83,-60,106,-74),(74,-47),(65,-50),(39,-29)],
                  LIME if queen else BONE,2)
        self.path([(3,1),(35,-10),(65,-6),(44,-5),(24,6)],MOSS,1)
        self.hatch(30,-21,6,15)
        self.ring(69,-24,24,INK,3,18,-.7)
        self.ring(68,-26,19,TEAL if queen else RUST,2,14,-.7)
        self.ring(65,-27,12,ICE if queen else GOLD,2,10,-.7)
        self.ring(66,-29,6,INK,1,11,.35)
        self.ring(62,-32,3,WHITE,0)
        for i in range(5):
            self.ring(54+12*i,19-10*i,3.5,BONE,1)

    def moth(self, queen):
        for sign in [-1,1]:
            self.c.save()
            self.c.scale(sign,1)
            self.path([(6,-24),(25,-79,55,-80,42,-59),(30,-58),(38,-66),(22,-60,22,-29,17,-18)],BONE,3)
            self.path([(5,14),(29,31),(38,55),(26,35),(7,28)],ASH,3)
            self.c.restore()
        self.path([(-16,5),(-27,41,6,78,-9,91),(28,66,23,29,17,6)],DARK)
        for y in [51,36,21]:
            self.path([(-10,y),(4,y+9),(16,y-3),(7,y+15)],FIRE if queen else BONE,2)
        self.path([(-26,-26),(-39,9),(-26,3),(-28,26),(-12,17),(1,38),(14,17),
                   (30,22),(24,5),(38,10),(26,-28)],BONE,4)
        self.path([(-22,-3),(-5,10),(-2,24),(10,5),(22,-4)],ASH,2)
        self.ring(0,-21,30,DARK,4,25)
        for x in [-16,16]:
            self.ring(x,-19,9,GOLD,2,13,x*.03)
            self.ring(x-2,-22,4,WHITE,0)
        if queen:
            self.path([(-25,-37),(-36,-70),(-10,-54),(1,-94),(12,-51),(34,-66),(23,-37),(1,-30)],BONE,4)
            self.globe(1,-52,11,False)
        self.hatch(-11,8,4,9)

    def draw(self, key, layer):
        # 图层的坐标原点在画布中心，朝下为正。
        if key in ('queen','grub'):
            if layer == 'wing':
                self.wing(key == 'queen')
            else:
                self.moth(key == 'queen')
        elif key == 'tower':
            if layer == 'flame':
                self.path([(-5,27),(-33,6,1,-4,-7,-45),(9,-33,17,-15,12,-6),(22,-16),
                           (26,7,19,21,7,26)],FIRE,3)
                self.path([(-6,22),(-16,8,3,0,4,-16),(4,6,21,14,6,23)],SUN,1)
                self.spark(-12,-21,6)
                return
            for side in [-1,1]:
                self.c.save()
                self.c.scale(side,1)
                self.path([(24,36),(49,26),(82,94),(101,99),(96,110),(50,108),(58,99)],ASH)
                self.path([(38,54),(76,98),(53,99)],DARK,2)
                self.path([(58,59),(69,75),(56,67)],BONE,1)
                self.leaf(70,102,.68,.87,LEAF,LIME)
                self.leaf(77,100,1.23,.58,MOSS,LIME)
                self.c.restore()
            self.path([(-44,40),(-57,-45),(55,-47),(43,40)],DARK)
            self.path([(-33,27),(-42,-47),(44,-44),(33,32)],WINE,3)
            for x in [-50,50]:
                self.plank(x-6,-44,85,12,1.57+x*.003)
            self.path([(-80,-37),(-36,-63,-25,-80,-13,-97),(15,-97),(26,-73,48,-50,82,-43),
                       (58,-31),(37,-41),(18,-31),(-6,-42),(-29,-29),(-49,-39)],MOSS)
            self.path([(-66,-43),(-30,-66),(-10,-92),(-24,-56),(-11,-63),(-31,-42),(-46,-48)],LEAF,2)
            self.path([(2,-93),(12,-60),(37,-47),(11,-70)],LIME,1)
            self.globe(0,-95,17,False)
            self.hatch(31,-47,5,9)
            self.plank(-61,34,122,21,-.04)
            self.path([(-35,54),(-23,78),(-39,99),(41,97),(25,78),(36,51)],MOSS)
            self.plank(-51,91,100,21,.03)
            self.globe(0,61,21,False)
            for x in [-71,68]:
                self.path([(x,-39),(x-2,9)],None,3)
                self.path([(x-1,5),(x+8,19),(x,33),(x-7,20)],GOLD,3)
        elif key == 'flower':
            if layer == 'petals':
                self.bloom(0,0,1.12)
                self.spark(-69,-29,12)
                self.spark(52,-55,9)
                return
            self.path([(-6,103),(46,37,-37,12,-21,-38),(-10,-42),(0,20,45,38,6,105)],MOSS)
            for i,a in enumerate([-1.38,1.25,-.85,.64,-.36,.24]):
                self.leaf(0,104,a,1.42-i*.07,LEAF if i%3 else MOSS,LIME)
            self.bloom(55,41,.47)
        elif key == 'cocoon':
            for s in (-1, 1):
                self.leaf(0,96,s*.98,1.65,MOSS,LIME)
                self.leaf(0,82,s*.62,1.79,LEAF,LIME)
                self.leaf(0,98,s*1.36,.96,RUST,GOLD)
            self.path([(0,84),(-82,18,-58,-51,8,-103),(63,-41,79,26,0,84)],DARK,6)
            self.path([(1,73),(-71,16,-46,-45,8,-96),(42,-26,65,8,1,73)],TEAL,3)
            for y in [-40,-16,9,31]:
                self.path([(-37,y),(34,y-33),(45,y-13),(-35,y+13)],BONE,3)
                self.path([(-42,y-13),(33,y+16),(33,y+28),(-42,y)],LEAF,2)
                self.hatch(-28,y,4,10)
            self.globe(0,0,30,False)
            self.spark(51,-63,15)
            self.spark(-55,-43,9)
        elif key == 'wrap':
            self.path([(-76,27),(-100,71,-38,92,21,95),(-13,76),(18,54),(-47,3)],ASH,5)
            self.path([(-93,-22),(-42,-69),(74,-68),(114,8),(38,66),(-74,47)],BONE,5)
            self.ring(52,-3,53,DARK,4,69,-.45)
            self.ring(52,-3,45,BONE,4,62,-.45)
            self.ring(52,-3,29,ASH,3,45,-.45)
            self.ring(52,-3,17,DARK,3,31,-.45)
            self.path([(-67,-45),(-42,-59),(-3,-55),(-18,-27,1,42,23,58),(-29,54)],LEAF,4)
            self.hatch(-83,17,4,25)
            self.bloom(-48,-10,.73)
        elif key == 'staff':
            self.path([(-8,116),(-13,90),(-6,43),(-15,19),(-8,21),(-9,-47),(11,-46),(6,4),
                       (22,-12),(9,31),(5,101)],ASH,4)
            self.path([(-6,92),(-3,11),(4,-18),(1,32)],BONE,1)
            for i in range(4):
                self.path([(-11,10+i*8),(12,2+i*8),(10,13+i*8),(-10,20+i*8)],LEAF,2)
            for side in [-1,1]:
                self.leaf(0,-32,side*.79,1.15,MOSS,LIME)
                self.leaf(0,-33,side*1.26,.72,LEAF,ICE)
            self.globe(0,-67,30)
            self.spark(4,-103,14)
        elif key in ('pollen','heart','wick'):
            if key == 'pollen':
                for x,y,r in [(12,-35,45),(-44,10,46),(37,24,53),(-6,58,30)]:
                    self.globe(x,y,r)
                for i in range(10):
                    self.ring(self.rng.randint(-97,96), self.rng.randint(-90,85),4,GOLD,2)
            else:
                for a in [-1.2,1.1,-.76,.64]:
                    self.leaf(0,70,a,1.37,MOSS,TEAL)
                self.path([(0,82),(-52,-4),(-34,-45),(18,-96),(53,-10),(30,42)],TEAL if key=='heart' else RUST)
                self.path([(2,68),(-24,-13),(17,-87),(10,-11)],ICE if key=='heart' else GOLD,2)
                self.globe(2,-8,25,key=='wick')
            self.spark(-39,-74,23)
            self.spark(70,-48,16)
        elif key == 'silk':
            for i in range(3):
                self.leaf(-40,86,-.26+.48*i,2.43-i*.15,[WINE,MOSS,LEAF][i],ICE)
            for i in range(5):
                self.path([(-53,21+12*i),(4,2+12*i),(-1,18+12*i),(-49,34+12*i)],BONE,3)
        elif key in ('pie','soup'):
            pie = key=='pie'
            self.path([(-92,-18),(-85,89,81,102,91,-19)],RUST if pie else LEAF,6)
            self.path([(-74,21),(-19,72,73,35,87,0),(51,115,-71,63,-74,21)],DARK,2)
            self.hatch(-40,46,10,23)
            self.ring(0,-14,96,BONE,6,49)
            self.ring(0,-16,82,FIRE if pie else WINE,3,36)
            for i in range(6):
                self.ring(-58+i*23,-15+sin(i*2)*13,12,GOLD if pie else RUST,2,8)
            if pie:
                for x in [-53,-19,15,49]:
                    self.path([(x-13,-44),(x+22,10),(x+10,15),(x-25,-38)],BONE,2)
            else:
                self.leaf(5,-11,.94,1.14,LEAF,LIME)
                self.leaf(7,-10,.32,.95,MOSS,LIME)
            self.bloom(-29,-34,.55)
        else:
            for j in range(24):
                self.c.rotate(pi/12)
                self.path([(0,-119),(12,-91),(3,-95),(-3,-74),(-5,-102)],'dc5332',2)
                self.path([(0,-74),(20,-72)],None,4,'ffba62')
            self.spark(0,0,53,'db4834')


def layers(key, clip, t):
    # 前景在先。每项依次为符号、平移、缩放和转角。
    if key in ('queen','grub'):
        u = t/(2*pi)
        y, tilt, size = 8*sin(t), .06*sin(t), 1
        width, flap = .82+.18*cos(3*t), .28*sin(3*t)
        if clip == 'takeoff':
            y = 66*(1-u)**3-23*sin(pi*u)
            width, flap = .32+.68*u, .64*sin(3*t)
        elif clip == 'fly':
            y, tilt = 12*sin(t), .14*sin(t)
            width, flap = .74+.26*cos(2*t), .46*sin(2*t)
        elif clip == 'charge':
            y, tilt = -31+4*sin(t*4), .045*sin(6*t)
            width, flap = .98+.04*cos(4*t), -.45+.12*sin(4*t)
        elif clip == 'dive':
            y, tilt = 31+3*sin(t), .19*sin(t)
            width, flap = .53+.13*cos(2*t), .77+.16*sin(t*2)
        elif clip == 'hit':
            y, tilt, flap = -22*sin(pi*u), -.36*sin(t), -.67*sin(pi*u)
        elif clip == 'fall':
            y, tilt, size = 104*u*u-20*sin(pi*u), 2.4*u*u, 1-.99*u*u
            width, flap = .96-.78*u, .55*sin(2*t)+u
        return [('body',0,y,size,size,tilt),
                *[('wing',0,y,s*size*width,size,tilt+s*flap) for s in (1,-1)]]
    out = [('body',0,0,1,1,0)]
    if clip == 'lit':
        out.insert(0, ('flame',0,0,1+.1*cos(t*2),1+.13*sin(3*t),.1*sin(t)))
    if key == 'flower' and clip == 'idle':
        out.insert(0, ('petals',-14+5*sin(t),-36,1,1,.12*sin(t)))
    if key == 'seal':
        size = .37+.05*cos(t) if clip == 'trail' else 1
        out = [('body',0,0,size,size,t/12)]
    return out


def render(c,key):
    for layer,x,y,sx,sy,angle in reversed(layers(key,'lit' if key=='tower' else 'idle',0)):
        c.save()
        c.translate(x,y)
        c.rotate(angle)
        c.scale(sx,sy)
        Brush(c).draw(key,layer)
        c.restore()


def compile_art(key):
    name = 'fkv_'+key
    symbols = ['body']
    clips = {'idle': 1}
    if key == 'tower':
        symbols.append('flame')
        clips['lit'] = 40
    if key == 'flower':
        symbols.append('petals')
        clips = {'idle':60,'picked':1}
    if key in ('queen','grub'):
        symbols.append('wing')
        clips.update(idle=36, takeoff=15, fly=18, charge=18, dive=12, hit=7, fall=24)
    if key == 'seal':
        clips.update(idle=20, trail=12)
    # 手中物件和锅中食物的替换符号，原点独立于地面动画。
    extra = {'staff':('swap_object',1.12,-30), 'pie':(name,.48,0), 'soup':(name,.48,0)}.get(key)
    src = {s:(i,1,0) for i,s in enumerate(symbols)}
    if extra:
        src[extra[0]] = (0,*extra[1:])
    def paint(c):
        for i,s in enumerate(symbols):
            c.save()
            c.translate(i*256+128,128)
            Brush(c).draw(key,s)
            c.restore()
    build = b'BILD'+pack('<III',6,len(src),len(src))+string(name)+pack('<I',1)+string('atlas-0.tex')
    vertices = b''
    for symbol in sorted(src,key=name_id):
        index,scale,dy = src[symbol]
        size = 256*scale
        build += pack('<4I4f2I',name_id(symbol),1,0,32 if symbol == 'swap_object' else 1,0,dy,size,size,len(vertices)//24,6)
        for i,j in [(0,0),(1,0),(0,1),(1,0),(1,1),(0,1)]:
            vertices += pack('<6f',(i-.5)*size,(j-.5)*size+dy,0,(i+index)/len(symbols),1-j,0)
    build += pack('<I',len(vertices)//24)+vertices+names(src)
    scale = dict(tower=1.82,queen=2.05,grub=.92,flower=1.06,cocoon=1.12,staff=.72,wick=.7,seal=1.65).get(key,.42)
    base = dict(queen=238,grub=124,wick=90,seal=0).get(key,100*scale)
    frames = sum(clips.values())
    count = sum(len(layers(key,k,0))*n for k,n in clips.items())
    anim = b'ANIM'+pack('<5I',4,count,frames,0,len(clips))
    for clip,n in clips.items():
        anim += string(clip)+pack('<BIfI',255,name_id(name),30,n)
        for i in range(n):
            parts = layers(key,clip,i*2*pi/n)
            anim += pack('<4fII',0,-base,270*scale,270*scale,0,len(parts))
            for j,(s,x,y,sx,sy,a) in enumerate(parts):
                co,si = scale*cos(a),scale*sin(a)
                anim += pack('<3I7f',name_id(s),0,name_id(s),co*sx,si*sx,-si*sy,co*sy,
                             x*scale,y*scale-base,(j-len(parts)+1)*5)
    anim += names([name,*symbols])
    path = 'anim/'+name+'.zip'
    with ZipFile(ROOT/path,'w') as z:
        for f,data in [('anim.bin',anim),('build.bin',build),('atlas-0.tex',texture(256*len(symbols),256,paint))]:
            z.writestr(ZipInfo(f),data,compress_type=ZIP_DEFLATED)
    rule = dict(build=name,bank=name,clips=list(clips))
    if extra:
        rule['symbols'] = {extra[0]: [0, 32 if key == 'staff' else 1]}
    return path,rule


def atlas(path,keys,cols,cell):
    # 原版物品栏和制作材料按图集切片的实际尺寸显示。
    scale = .49 * cell / 128
    def paint(c):
        for i,key in enumerate(keys):
            c.save()
            c.translate((i%cols+.5)*cell,(i//cols+.5)*cell)
            c.scale(scale,scale)
            render(c,key)
            c.restore()
    path.with_suffix('.tex').write_bytes(texture(cell*cols,cell*cols,paint))
    xml = [f'<Atlas><Texture filename="{path.name}.tex" /><Elements>']
    for i,key in enumerate(keys):
        x,y = i%cols,i//cols
        name = 'fkv_'+key if cols>1 else 'modicon'
        xml.append(f'    <Element name="{name}.tex" u1="{x/cols}" u2="{(x+1)/cols}" '
                   f'v1="{1-(y+1)/cols}" v2="{1-y/cols}" />')
    path.with_suffix('.xml').write_text('\n'.join(xml)+'\n</Elements></Atlas>\n')


if __name__ == '__main__':
    atlas(ROOT/'images/fkv',KEYS,4,64)
    atlas(ROOT/'modicon',['queen'],1,128)
    atlases = {'images/fkv.xml':dict(icons=['fkv_'+k+'.tex' for k in KEYS],size=[64,64]),
               'modicon.xml':dict(icons=['modicon.tex'],size=[128,128])}
    manifest = dict(atlases=atlases,animations=dict(compile_art(k) for k in KEYS))
    (ROOT/'flint.assets.json').write_text(json.dumps(manifest,indent=2)+'\n')
    sheet = cairo.ImageSurface(cairo.FORMAT_ARGB32,1200,670)
    c = cairo.Context(sheet)
    c.set_source_rgb(.8,.72,.57)
    c.paint()
    for key,x,y,size in [('tower',202,213,1.52),('queen',606,220,1.74),('flower',1010,220,1.36),
                         *[(k,63+i*119,535,.49) for i,k in enumerate('pollen staff grub wick silk heart pie soup wrap cocoon'.split())]]:
        c.save()
        c.translate(x,y)
        c.scale(size,size)
        render(c,key)
        c.restore()
    Path('dist').mkdir(exist_ok=True)
    sheet.write_to_png('dist/fk_vigil.png')
