"""The RARM app icon: a blue game library with a trophy on its side.
python draw.py  ->  app-icon.svg (40 px and up) and app-icon-small.svg (under 40 px, fewer and bigger parts)"""
from flat_iso import *
BL, OC, CR = PAL['blue'], PAL['ochre'], PAL['cream']; SKY = ('#DCEBF8', '#A3C8E8', '#7DA8D1'); BACK, WALL = '#1D3F69', '#17345A'
C = {'o': OC, 'c': CR, 's': SKY}
def shelf(y0, y1, it, m=9): return niche(m, y0, 120-m, y1, [(w, h, C[k]) for w, h, k in it], BACK, WALL, BL[0], 4, 9)
def trophy():
    return P('M31 13H89C89 48 80 68 69 75V86H51V75C40 68 31 48 31 13Z', OCHRE)+f'<path d="M33 25H16C16 46 25 57 48 61M87 25H104C104 46 95 57 72 61" fill="none" stroke="{OCHRE}" stroke-width="8.5"/>'+P(B(35, 92, 50, 14, 2), OCHRE)
def small_trophy():
    return P('M26 14H94C94 52 82 68 70 76V88H88V106H32V88H50V76C38 68 26 52 26 14Z', OCHRE)+f'<path d="M30 28H14C14 48 24 58 48 61M90 28H106C106 48 96 58 72 61" fill="none" stroke="{OCHRE}" stroke-width="11"/>'
def small_shelf():   # three flat cases, no depth lines: they only turn to mush at 16 px
    s = P(B(12, 12, 96, 96), BACK)
    for x, y, c in ((18, 24, OC[1]), (47, 38, CR[0]), (76, 24, SKY[1])): s += P(B(x, y, 25, 108-y), c)
    return s
big = shelf(9, 56, [(16, 33, 'o'), (13, 28, 'c'), (16, 34, 's'), (13, 30, 'o'), (16, 33, 'c')])+shelf(64, 111, [(13, 30, 'c'), (16, 34, 's'), (16, 32, 'o'), (13, 28, 'c'), (16, 33, 's')])
for name, l, r in (('app-icon', big, trophy()), ('app-icon-small', small_shelf(), small_trophy())):
    open(name+'.svg', 'w').write(icon('RARM', box(0, 0, 0, 120, 120, 120, 'blue', 13, l, r)))
