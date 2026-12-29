"""Simple stretches, marching and flat walking, made with the source's motion tool (MIT).

An overhead triceps stretch was tried and left out: without a weight to hold it did not read as one.

Copied into motions/sets of the pinned upstream clone by build.py, which builds only these.
"""
from lib import *
import numpy as np
from body import V, unit, pitch, yaw, roll
from flow import mirror, ease, spread
from gym import Piece
from sets.m_core import matf
from sets.r_cardio import on_deck, cycle, gait, WALK, WALKM

# One side, then the other: into the stretch, a long hold, out, and the same mirrored.
SIDES2 = [(0, 0), (.03, 0), (.16, 1), (.38, 1), (.48, 0), (.53, 0), (.66, 2), (.88, 2), (.98, 0), (1, 0)]
HOLD1 = [(0, 0), (.05, 0), (.30, 1), (.75, 1), (.97, 0), (1, 0)]


def both_sides(name, m, start, end, base, seconds=11.0, **kw):
    ex(name, m, [start, end, mirror(end)], seconds, SIDES2, base, **kw)


def once(name, m, start, end, base, seconds=8.0, **kw):
    ex(name, m, [start, end], seconds, HOLD1, base, **kw)


# --- where parts of a standing body are, for hands that hold them
def hips_at(p):
    b, S = p['b'], p['S']
    return V(p['hip'][0] * S, b.p['hips'][1] - p['drop'] * b.h, b.p['hips'][2] + p['hip'][2] * S)


def trunk(p):
    P = yaw(p['turn']) @ pitch(p['lean']) @ roll(p['pside']) @ yaw(p['pturn'])
    return P, P @ yaw(p['twist']) @ roll(p['side']) @ pitch(p['bend'])


def shoulder(p, k):
    b = p['b']; P, C = trunk(p)
    waist = hips_at(p) + P @ (b.p['waist'] - b.p['hips'])
    return waist + C @ (b.p['shoulder' + k] - b.p['waist'])


def hanging(p, k):
    b = p['b']; sd = -1 if k == 'L' else 1
    return shoulder(p, k) + unit(V(sd * .20, -1, .03)) * (b.arm + .07)


def reach(p, k, target, amount, around=(0, 0, 0)):
    """From hanging to `target`, bowing out by `around` on the way."""
    sd = -1 if k == 'L' else 1; a = float(np.clip(amount, 0, 1))
    return hanging(p, k) * (1 - a) + target * a + V(sd * around[0], around[1], around[2]) * np.sin(np.pi * a)


# --- 1. hamstrings, standing: one heel out, hips back
STAND = dict(fw=.048, fo=6, kn=(.08, 0, 1))
HIPS_ = dict(u=(.804, -.516, -.297), el=(1, 0, -.5), eb=121, tw=40)
both_sides('Standing hamstring stretch', 'h ca.45 g.3',
           dict(**HIPS_, drop=.006),
           # this leg's heel is out in front, toes up; the other knee gives and the hips go back
           dict(**HIPS_, fzL=.43, fpL=-28, knL=(.02, 0, 1), fzR=-.03, knR=(.12, 0, 1), drop=.054, hip=(0, 0, -.17), lean=46, bend=-6, nod=-14),
           STAND, root='high', rig='palm', camera=(-1, .18, .70))


# --- 2. quadriceps, standing with a hand on the wall
WALL_Z = .56


def quad_hold(k, sw, p):
    """sw: 1 the hand holds its own ankle behind; -1 the hand rests on the wall."""
    sd = -1 if k == 'L' else 1; b = p['b']; S = p['S']
    if sw >= 0:
        ankle = hips_at(p) + V(sd * p['ft' + k][0], p['ft' + k][1], p['ft' + k][2]) * S
        target = ankle + V(sd * .06, .015, -.03)
        # the foot comes up first, then the hand takes it
        return reach(p, k, target, ease((sw - .55) / .45), around=(.06, 0, -.03)), V(0, -.3, 1)
    wall = V(sd * .17, b.p['hips'][1] + .34, WALL_Z * S - .08)
    return reach(p, k, wall, -sw, around=(.06, 0, -.04)), V(-sd * .25, 1, 0)


def quad_wall(g):
    z = WALL_Z * g.S
    g.box([0, 1.0, z + .03], [1.1, 2.0, .06], 0xDDE2E6, .01)


def standing_foot(S):
    """Where a planted ankle is from the hips, for each side, on the body of this size."""
    male = S > .97
    y = -((.955 - .085) if male else (.90 - .08)) / S + .012
    return dict(ftL=(.093, y, -.02), ftR=(.093, y, -.02))


both_sides('Standing quad stretch', 'q hf.5',
           dict(swL=0, swR=0, drop=.012, fpL=0, fpR=0),
           # this leg folds behind with the knees together, the other hand rests on the wall
           dict(swL=1, swR=-1, ftL=(.085, -.10, -.25), knL=(.0, -.6, 1), fpL=105, knR=(.05, 0, 1), drop=.012, hip=(.05, 0, 0)),
           dict(fo=4, kn=(.05, 0, 1)),
           root='high', leg='ik', arm='on', hold=quad_hold, stiff=True, gear=quad_wall, own=standing_foot, rig='palm', camera=(-1, .14, .30))


# --- 3. calf against the wall
CALF_Z = .62


def calf_hold(k, sw, p):
    sd = -1 if k == 'L' else 1; b = p['b']; S = p['S']
    return V(sd * .20, b.p['hips'][1] + .36, CALF_Z * S - .085), V(-sd * .3, 1, 0)


def calf_wall(g):
    g.box([0, .95, CALF_Z * g.S + .03], [1.1, 1.9, .06], 0xDDE2E6, .01)


# the feet are set once for each side and stay there: only the hips and the front knee move
STANCE = dict(fzL=-.47, fzR=.17, drop=.075, lean=6, hip=(0, 0, -.06), knL=(.03, 0, 1), knR=(.08, 0, 1))
PUSH = dict(STANCE, drop=.098, lean=20, nod=-6, hip=(0, 0, .07))
EVEN = dict(fzL=0, fzR=0, drop=.012, lean=8, hip=(0, 0, .10))
ex('Wall calf stretch', 'ca', [EVEN, STANCE, PUSH, mirror(STANCE), mirror(PUSH)], 14.0,
   [(0, 0), (.02, 0), (.10, 1), (.18, 2), (.32, 2), (.39, 1), (.45, 0), (.52, 0), (.60, 3), (.68, 4), (.82, 4), (.89, 3), (.95, 0), (1, 0)],
   dict(fw=.058, fo=2), root='high', arm='on', hold=calf_hold, stiff=True, gear=calf_wall, rig='palm', camera=(-1, .16, .25))


# --- 4. figure four, sitting on the floor with the hands behind
def four(k, z=0.):
    """End pose with leg k crossed over the other knee. z: how far the hips have come towards the planted foot."""
    o = 'R' if k == 'L' else 'L'
    return {'ft' + o: (.11, -.035, .47 - z), 'kn' + o: (.02, 1, .05), 'ft' + k: (-.155, .28 + .4 * z, .36 - z), 'kn' + k: (1, .22, .12), 'fo' + k: 30, 'fp' + k: 0, 'hip': (0, .115, z)}


SIT = dict(hip=(0, .115, 0), h=(.25, 0, -.34), el=(.35, 0, -1), hy=-110, ft=(.11, -.035, .47), kn=(.05, 1, .05), ap=0)
FOUR_A = dict(lean=-30, bend=6, nod=10, **four('L'))
FOUR_B = dict(lean=-4, bend=-8, nod=0, **four('L', .10))

both_sides('Seated figure four stretch', 'g ab.7 h.35', FOUR_A, FOUR_B, SIT, root='fix', leg='ik', arm='flat', rig='palm-flat', gear=matf(-.80, .90), camera=(-1, .36, .55))


# --- 5. child's pose
once("Child's pose", 'la lb.8 g.5 ub.4',
     dict(lean=80, bend=4, hf=80, kb=90, nod=-18, h=(.17, 0, .50)),
     dict(lean=93, bend=8, hf=145, kb=141, nod=-6, h=(.15, 0, .74)),
     dict(ap=72, ha=10, hr=0, el=(.55, .25, -.6), hy=4, pin=(0, .058, 0)),
     seconds=8.0, root='pin', at='kneeR', axes=(0, 1, 1), leg='fk', arm='flat', rig='palm-flat', gear=matf(-.80, 1.05), camera=(-1, .34, .45))


# --- 6. one arm across the chest. sw: 1 this arm is stretched, -1 this hand holds the other arm, 0 it hangs
def steer(p, k, a, elbow, thumb):
    """Where the point of the elbow looks and where the thumb points, along the way from hanging (a=0) to the end (a=1).
    A single direction for the whole way would flip the elbow over as the arm rises."""
    def along(path):
        n = len(path) - 1; i = min(int(a * n), n - 1); t = a * n - i
        return tuple(unit(unit(V(*path[i])) * (1 - t) + unit(V(*path[i + 1])) * t))
    p['el' + k] = along(elbow)
    return V(*along(thumb)) * V(-1 if k == 'L' else 1, 1, 1)


HANG_EL = (.3, 0, -1)


def cross_hold(k, sw, p):
    sd = -1 if k == 'L' else 1; b = p['b']; o = 'R' if k == 'L' else 'L'; a = float(min(1, abs(sw)))
    across = lambda side: unit(V((-1 if side == 'L' else 1) * -.84, -.12, .53))
    if sw >= 0:       # straight across the chest
        th = steer(p, k, a, [HANG_EL, (.4, -.6, -.6), (.2, -1, -.2)], [(0, .1, 1), (0, .7, .7), (0, 1, 0)])
        target = shoulder(p, k) + across(k) * (b.arm + .088)
        return reach(p, k, target, a, around=(-.02, -.02, .20)), th
    th = steer(p, k, a, [HANG_EL, (.4, -.9, -.3), (.15, -1, 0)], [(0, .1, 1), (0, .8, .6), (-.6, .8, 0)])
    elbow = shoulder(p, o) + across(o) * b.upper
    target = elbow + V(sd * .0, .10, .115)
    return reach(p, k, target, a, around=(.07, 0, .14)), th


DOWN = dict(u=(.15, -1, .03), el=(.3, 0, -1))


def arms(s, el, other):
    """End pose with arm s stretched and the other hand holding it."""
    o = 'R' if s == 'L' else 'L'
    return {'sw' + s: 1, 'sw' + o: -1, 'el' + s: el, 'el' + o: other}


both_sides('Shoulder across the chest stretch', 'rd ub.5 sd.35', dict(swL=0, swR=0), arms('L', (.2, -1, -.2), (.5, -.8, -.3)), dict(DOWN, fw=.050, fo=7), root='high', arm='on', hold=cross_hold, stiff=True, rig='palm', camera=(-.45, .16, 1))


# --- 7. knees to chest
OUT = .055      # from the middle of the shin to the middle of the fist


def knee_hold(k, sw, p):
    """Hands round the shins, just below the knees."""
    sd = -1 if k == 'L' else 1; b = p['b']; S = p['S']
    # lying on the back: the head is towards -z and up is +y, so a standing (x, y, z) lies at (x, z, -y)
    x, y, z = b.p['hip' + k] - b.p['hips']
    hip = V(0, p['hip'][1] * S, 0) + V(x, z, -y)
    hf, kb, ha = np.radians(p['hf' + k]), np.radians(p['kb' + k]), np.radians(p['ha' + k])
    thigh = V(sd * np.sin(ha), -np.cos(hf) * np.cos(ha), np.sin(hf) * np.cos(ha))
    shin = V(0, -np.cos(hf - kb), np.sin(hf - kb))
    return hip + thigh * b.thigh + shin * .11 + V(sd * OUT, .02, 0), V(0, .3, -1)

ex('Knees to chest', 'lb g.6', [
    dict(hf=218, kb=136, ha=6, bend=1, nod=3, hip=(0, .116, 0)),
    dict(hf=244, kb=146, ha=5, bend=15, nod=12, hip=(0, .135, 0)),
], 8.0, HOLD1,
    dict(lean=-90, ap=18, el=(1, .55, 0)),
    root='rest', on=('pelvis', 'chest'), leg='fk', lf='w', arm='on', hold=knee_hold, stiff=True, rig='palm', gear=matf(-1.0, 1.0), camera=(-1, .42, .50))


# --- 8. marching on the spot: the knee comes up in front, the other arm with it
def march(p):
    def leg(q):
        up = max(0., np.sin(2 * np.pi * q)) ** 1.6
        return up
    out = {}
    for k, q in (('L', p), ('R', p + .5)):
        up = leg(q % 1); arm = np.sin(2 * np.pi * (q + .5))
        out.update({'fy' + k: .26 * up, 'fz' + k: .13 * up, 'fp' + k: 22 * up, 'u' + k: (.17, -1, .04 + .42 * arm), 'eb' + k: 52 + 24 * max(0, arm)})
    out.update(drop=.008 - .004 * max(leg(p % 1), leg((p + .5) % 1)), hip=(0, 0, 0))
    return out


cycle('Marching on the spot', 'hf q.7 ca.5 g.4 co.3', march, 1.5, N=16,
      base=dict(fw=.044, fo=5, kn=(.08, .1, 1), el=(.35, 0, -1), tw=82), rig='palm', fast=60, camera=(-1, .16, .75))

# --- 9. walking on a level treadmill
on_deck('Treadmill walk', 1.20, 0, WALKM, **{**WALK, 'L': .29, 'B': .30, 'arms': 20})
# the same gym3d treadmill, level, that the source puts under its own run and incline walk
walk = ALL[-1]
walk['gear'] = lambda g, P=Piece('treadmill', at=(0, 0, .30)): g.place(P, skip=(2,))
walk['spec']['modes']['raised'] = lambda S: .203
