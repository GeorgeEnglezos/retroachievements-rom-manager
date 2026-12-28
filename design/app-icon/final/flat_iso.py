"""Flat isometric drawing helpers (see references/flat-isometric-style.md).
Solid colours only: three tones per material, no gradients, shadows, outlines or background tile.
Usage: import this, build a body from box()/niche()/extrude(), pass it to icon(name, body) -> SVG text.
Run `python flat_iso.py out.svg` for a demo."""
import sys, math
C30 = math.sqrt(3)/2; PTS = []; DEFS = []
PAL = dict(blue=('#A3C8E8', '#3F7AB8', '#2A578A'), navy=('#6C83A8', '#364C73', '#243452'), plum=('#CBAACB', '#81538B', '#5B3866'), teal=('#97D3CB', '#3D938C', '#2A6A65'),
           sand=('#F5E6CB', '#DDBF92', '#BC9764'), rust=('#EDAA92', '#D26C50', '#A54C36'), grey=('#E4E6E6', '#B4BABE', '#868F96'), ink=('#626975', '#343A44', '#22262E'), ochre=('#F7D88F', '#E5AC41', '#BA8427'), cream=('#FFFBF5', '#F1E7D8', '#D3C5B0'), green=('#8CCFAD', '#46996F', '#326D4F'))
CREAM, OCHRE, RUST, INK = '#F8F1EA', '#EBB44B', '#D26C50', '#22262E'
def pr(x, y, z): return ((x-y)*C30, (x+y)/2-z)
def poly(p): return 'M'+'L'.join(f'{a:.2f} {b:.2f}' for a, b in p)+'Z'
def rnd(p, r):
    o = []
    for i, q in enumerate(p):
        a, b = p[i-1], p[(i+1) % len(p)]; k = []
        for t in (a, b):
            d = math.dist(q, t); m = min(r, d*.45)/d; k.append((q[0]+(t[0]-q[0])*m, q[1]+(t[1]-q[1])*m))
        o.append(f'{"L" if i else "M"}{k[0][0]:.2f} {k[0][1]:.2f}Q{q[0]:.2f} {q[1]:.2f} {k[1][0]:.2f} {k[1][1]:.2f}')
    return ''.join(o)+'Z'
def P(d, c, e=''): return f'<path d="{d}" fill="{c}"{e}/>'
def S(d, c, w, cap='round'): return f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="{cap}" stroke-linejoin="round"/>'
def B(x, y, w, h, r=0):
    r = min(r, w/2, h/2); return f'M{x+r} {y}H{x+w-r}Q{x+w} {y} {x+w} {y+r}V{y+h-r}Q{x+w} {y+h} {x+w-r} {y+h}H{x+r}Q{x} {y+h} {x} {y+h-r}V{y+r}Q{x} {y} {x+r} {y}Z'
def O(x, y, r): return f'M{x-r} {y}A{r} {r} 0 1 1 {x+r} {y}A{r} {r} 0 1 1 {x-r} {y}Z'
def plus(x, y, s, w): return f'M{x-w} {y-s}H{x+w}V{y-w}H{x+s}V{y+w}H{x+w}V{y+s}H{x-w}V{y+w}H{x-s}V{y-w}H{x-w}Z'
def star(x, y, r, k=.46): return poly([(x+(r if i % 2 == 0 else r*k)*math.sin(i*math.pi/5), y-(r if i % 2 == 0 else r*k)*math.cos(i*math.pi/5)) for i in range(10)])
def soft(d, c, w): return f'<path d="{d}" fill="{c}" stroke="{c}" stroke-width="{w}" stroke-linejoin="round"/>'
def box(x, y, z, w, d, h, pal, r=8, left='', right='', top='', tone=None):
    """Box with its near corner toward the viewer. Decals use face coordinates: u to the right, v down."""
    T, Lf, Rt = tone or PAL[pal]; a = lambda i, j, k: pr(x+i*w, y+j*d, z+k*h)
    hull = [a(0, 0, 1), a(1, 0, 1), a(1, 0, 0), a(1, 1, 0), a(0, 1, 0), a(0, 1, 1)]; PTS.extend(hull)
    i = f'h{len(DEFS)}'; DEFS.append(f'<clipPath id="{i}"><path d="{rnd(hull, r)}"/></clipPath>')
    e = .35; o = a(0, 0, 1); l = a(0, 1, 1); f = a(1, 1, 1)
    return (f'<g clip-path="url(#{i})">'+P(poly([a(0, 0, 1), a(1, 0, 1), a(1, 0, 0), a(1, 1, 0), a(0, 1, 0), a(0, 1, 1)]), Lf)
        + f'<g transform="matrix({C30:.4f} .5 {-C30:.4f} .5 {o[0]:.2f} {o[1]:.2f})">'+P(B(-e, -e, w+2*e, d+2*e), T)+top+'</g>'
        + f'<g transform="matrix({C30:.4f} .5 0 1 {l[0]:.2f} {l[1]:.2f})">'+P(B(0, 0, w+e, h+e), Lf)+left+'</g>'
        + f'<g transform="matrix({C30:.4f} -.5 0 1 {f[0]:.2f} {f[1]:.2f})">'+P(B(0, 0, d+e, h+e), Rt)+right+'</g></g>')
def extrude(loops, depth, pal, decal=''):
    """Extrudes 2D outlines (u right, v down, outer loop clockwise, holes counter-clockwise) backwards."""
    T, Lf, Rt = PAL[pal]; q = []
    for lp in loops:
        for i, (u, v) in enumerate(lp):
            u2, v2 = lp[(i+1) % len(lp)]; nx, ny = v2-v, u-u2   # outward normal, v pointing down
            if nx > .01 or ny < -.01:
                c = T if -ny > nx*.6 else Rt; f = [pr(u, 0, -v), pr(u2, 0, -v2), pr(u2, -depth, -v2), pr(u, -depth, -v)]; q.append(((u+u2)/2-(v+v2)/2, f, c)); PTS.extend(f)
    q.sort(key=lambda t: t[0]); s = ''.join(f'<path d="{poly(f)}" fill="{c}" stroke="{c}" stroke-width=".6"/>' for _, f, c in q)
    d = ''.join(poly(lp) for lp in loops); return s+f'<g transform="matrix({C30:.4f} .5 0 1 0 0)"><path fill-rule="evenodd" d="{d}" fill="{Lf}"/>{decal}</g>'
def icon(name, body):
    xs, ys = [p[0] for p in PTS], [p[1] for p in PTS]; w, h = max(xs)-min(xs), max(ys)-min(ys); m = max(w, h)*1.05
    x, y = (max(xs)+min(xs)-m)/2, (max(ys)+min(ys)-m)/2
    s = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x:.2f} {y:.2f} {m:.2f} {m:.2f}"><title>{name}</title><defs>{"".join(DEFS)}</defs>{body}</svg>'; PTS.clear(); DEFS.clear(); return s
def niche(x0, y0, x1, y1, items, back, wall, floor, inset=5, depth=9, flip=0):
    """Recessed shelf on a box face, in face coordinates. items = [(width, height, (light, mid, dark)), ...].
    flip = face width when drawn on the right face, 0 on the left face (depth then runs the right way)."""
    i = f'h{len(DEFS)}'; DEFS.append(f'<clipPath id="{i}"><path d="{B(x0, y0, x1-x0, y1-y0)}"/></clipPath>'); t = 40
    f = lambda c, *p: P(poly(p), c)
    s = P(B(x0, y0, x1-x0, y1-y0), back)+f(wall, (x0, y0), (x0, y1), (x0+inset+depth, y1-inset-depth), (x0+inset+depth, y0-t))+f(floor, (x0, y1), (x1, y1), (x1+t, y1-inset-depth), (x0+inset+depth, y1-inset-depth))
    x = x0+3
    for w, h, (lt, md, dk) in items:
        front, side = (dk, md) if flip else (md, dk); a, b, y = x+inset, x+inset+w, y1-inset
        s += f(side, (b, y-h), (b, y), (b+depth, y-depth), (b+depth, y-h-depth))+f(lt, (a, y-h), (b, y-h), (b+depth, y-h-depth), (a+depth, y-h-depth))+P(B(a, y-h, w, h), front)+P(B(a+w*.22, y-h+w*.35, w*.56, h*.42, .8), back)   # dark label
        x += w+1.2
    s = f'<g clip-path="url(#{i})">{s}</g>'
    return f'<g transform="matrix(-1 0 0 1 {flip} 0)">{s}</g>' if flip else s
if __name__ == '__main__':
    b = PAL['blue']; books = [(12, 40, PAL['ochre']), (12, 36, PAL['cream']), (12, 40, PAL['blue'])]
    open(sys.argv[1], 'w').write(icon('Demo', box(0, 0, 0, 120, 120, 120, 'blue', 13, niche(9, 9, 111, 111, books, b[2], '#1B3A60', b[0]))))
