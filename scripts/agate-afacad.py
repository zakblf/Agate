# Builds Agate Afacad: Afacad with the logo's t, in every weight.
# Usage: python3 scripts/agate-afacad.py Afacad[wght].ttf Afacad-Italic[wght].ttf AgateAfacad[wght].ttf AgateAfacad-Italic[wght].ttf
# Sources: https://github.com/google/fonts/tree/main/ofl/afacad (SIL OFL 1.1)
import math, sys
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._g_l_y_f import Glyph, GlyphCoordinates
from fontTools.ttLib.tables.TupleVariation import TupleVariation
from fontTools.varLib.instancer import instantiateVariableFont as I

def pts(font, name):
    g = font['glyf'][name]
    c, ends, flags = g.getCoordinates(font['glyf'])
    return [tuple(p) for p in c], [f & 1 for f in flags]

def newt(font, s):
    t, tf = pts(font, 't'); j, jf = pts(font, 'uni0237')
    assert len(t) == 12 and all(tf) and len(j) == 10, (len(t), len(j))
    un = lambda p: p[0] - p[1] * s
    C = un(t[11]) + un(j[4])
    def M(p):
        U = C - un(p); Y = p[1] + 300
        return (U + Y * s, Y)
    P = t[1:11] + [M(j[4]), M(j[3]), M(j[2]), M(j[1]), M(j[0]), M(j[9]), M(j[8]), M(j[7])]
    F = [1]*10 + [1, 0, 0, 1, 1, 0, 0, 1]
    assert [jf[i] for i in (4,3,2,1,0,9,8,7)] == F[10:], jf
    return P, F

def build(src, out, family):
    vf = TTFont(src)
    s = math.tan(math.radians(-vf['post'].italicAngle))
    lo = I(TTFont(src), {'wght': 400}); hi = I(TTFont(src), {'wght': 700})
    Plo, F = newt(lo, s); Phi, _ = newt(hi, s)
    rnd = lambda P: [(round(x), round(y)) for x, y in P]
    Plo, Phi = rnd(Plo), rnd(Phi)
    orig = list(vf['gvar'].variations['t']); assert len(orig) == 1
    g = Glyph(); g.numberOfContours = 1
    g.coordinates = GlyphCoordinates(Plo); g.flags = bytearray(F)
    g.endPtsOfContours = [len(Plo) - 1]; g.program = vf['glyf']['t'].program
    vf['glyf']['t'] = g; g.recalcBounds(vf['glyf'])
    # phantom deltas: keep the original ones
    oc = orig[0].coordinates
    ph = [d if d is not None else (0, 0) for d in oc[-4:]]
    deltas = [(b[0]-a[0], b[1]-a[1]) for a, b in zip(Plo, Phi)] + ph
    vf['gvar'].variations['t'] = [TupleVariation({'wght': (0.0, 1.0, 1.0)}, deltas)]
    adv, lsb = vf['hmtx']['t']; assert g.xMin == lsb, (g.xMin, lsb)
    # drop the t_t ligature from dlig so the old t never shows
    G = vf['GSUB'].table
    for l in G.LookupList.Lookup:
        for st in l.SubTable:
            st = getattr(st, 'ExtSubTable', st)
            if hasattr(st, 'ligatures') and 't' in st.ligatures:
                st.ligatures['t'] = [x for x in st.ligatures['t'] if x.LigGlyph != 't_t']
                if not st.ligatures['t']: del st.ligatures['t']
    # rename
    ps = family.replace(' ', '')
    for r in vf['name'].names:
        if r.nameID in (0, 7, 8, 9, 11, 12, 13, 14): continue
        v = r.toUnicode()
        v2 = v.replace('Afacad', ps) if r.nameID in (6, 25) or '-' in v and ' ' not in v else v.replace('Afacad', family)
        if v2 != v: r.string = v2
    vf['name'].setName(vf['name'].getDebugName(0) + '\nModified 2026 for Agate: redrawn t (hook from the j).', 0, 3, 1, 0x409)
    vf.save(out)
    return Plo, Phi

if __name__ == '__main__':
    build(sys.argv[1], sys.argv[3], 'Agate Afacad')
    build(sys.argv[2], sys.argv[4], 'Agate Afacad')
