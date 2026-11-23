#!/usr/bin/env python3
"""
Neuroevolution trainer for Expanse warship tactical neural networks.
Pure Python 3 standard library only (zero external dependencies).

Trains two compact MLPs using Antithetic Rank-Weighted Evolution Strategies (NES/ES)
with Adam momentum updates and elitism over physically grounded Newtonian Expanse
combat simulations:

  1. evasion_net  (16 -> 20 -> 12 -> 5, tanh):
     - Continuous 3D evasive jink direction & amplitude timed to defeat constant-accel
       quadratic railgun lead prediction (Ballistics.lead_dir).
     - Optimal burn g-limit scaling balancing hard evasion vs crew g-LOC blackout &
       juice toxicity (CrewMember.update_g).
     - Defensive roll/orientation preference (intact PDC hemisphere toward torpedoes vs
       damaged armor/weakened structural joints rotated away from railgun threat).

  2. tactical_net (16 -> 16 -> 12 -> 4, tanh):
     - Continuous range-band aggressiveness (press in vs standoff/kite).
     - Railgun firing commitment / lead-patience threshold.
     - Flank / slashing-run lateral drive intensity.
     - EMCON stealth coasting discipline (e.g. Amun-Ra drifting dark until ambush range).

Exports trained weights directly to scripts/ai_weights.gd.
Reproducible with a fixed seed (--seed, default 2026).
"""

import argparse
import math
import multiprocessing as mp
import os
import random
import time
from typing import List, Sequence, Tuple

TAU = 2.0 * math.pi
G = 9.81

EVASION_DIMS = [16, 20, 12, 5]
TACTICAL_DIMS = [16, 16, 12, 4]


# ---------------------------------------------------------------------------
# Compact pure-Python MLP matching scripts/neural_net.gd bit-for-bit
# ---------------------------------------------------------------------------

def param_count(dims: Sequence[int]) -> int:
    total = 0
    for i in range(len(dims) - 1):
        total += dims[i] * dims[i + 1] + dims[i + 1]
    return total


def unpack_layers(dims: Sequence[int], params: Sequence[float]):
    layers = []
    off = 0
    for l in range(len(dims) - 1):
        in_n = dims[l]
        out_n = dims[l + 1]
        w_len = in_n * out_n
        w = params[off : off + w_len]
        off += w_len
        b = params[off : off + out_n]
        off += out_n
        layers.append((in_n, out_n, w, b))
    return layers


def mlp_forward(layers, x: Sequence[float]) -> List[float]:
    cur = x
    tanh = math.tanh
    for in_n, out_n, w, b in layers:
        nxt = [0.0] * out_n
        row = 0
        for o in range(out_n):
            acc = b[o]
            for i in range(in_n):
                acc += w[row + i] * cur[i]
            row += in_n
            if acc > 20.0:
                acc = 20.0
            elif acc < -20.0:
                acc = -20.0
            nxt[o] = tanh(acc)
        cur = nxt
    return cur


def clamp(v: float, lo: float, hi: float) -> float:
    if v < lo:
        return lo
    if v > hi:
        return hi
    return v


# ---------------------------------------------------------------------------
# Ballistics helper matching scripts/ballistics.gd
# ---------------------------------------------------------------------------

def ballistics_lead_dir(
    sx: float, sy: float, sz: float,
    svx: float, svy: float, svz: float,
    tx: float, ty: float, tz: float,
    tvx: float, tvy: float, tvz: float,
    tax: float, tay: float, taz: float,
    speed: float,
) -> Tuple[float, float, float, float]:
    """Returns (dx, dy, dz, intercept_t) using the same quadratic refinement as Ballistics.lead_dir."""
    rpx, rpy, rpz = tx - sx, ty - sy, tz - sz
    rvx, rvy, rvz = tvx - svx, tvy - svy, tvz - svz
    a = rvx * rvx + rvy * rvy + rvz * rvz - speed * speed
    b = 2.0 * (rpx * rvx + rpy * rvy + rpz * rvz)
    c = rpx * rpx + rpy * rpy + rpz * rpz
    t = -1.0
    if abs(a) < 1e-6:
        if abs(b) > 1e-6:
            t = -c / b
    else:
        disc = b * b - 4.0 * a * c
        if disc < 0.0:
            return (0.0, 0.0, 0.0, -1.0)
        sq = math.sqrt(disc)
        t1 = (-b - sq) / (2.0 * a)
        t2 = (-b + sq) / (2.0 * a)
        t = min(t1, t2) if (t1 > 0.0 and t2 > 0.0) else max(t1, t2)
    if t <= 0.0:
        return (0.0, 0.0, 0.0, -1.0)
    if tax != 0.0 or tay != 0.0 or taz != 0.0:
        for _ in range(3):
            ht2 = 0.5 * t * t
            ax = rpx + rvx * t + tax * ht2
            ay = rpy + rvy * t + tay * ht2
            az = rpz + rvz * t + taz * ht2
            t = math.sqrt(ax * ax + ay * ay + az * az) / speed
            if t > 30.0:
                return (0.0, 0.0, 0.0, -1.0)
    ht2 = 0.5 * t * t
    ox = rpx + rvx * t + tax * ht2
    oy = rpy + rvy * t + tay * ht2
    oz = rpz + rvz * t + taz * ht2
    ln = math.sqrt(ox * ox + oy * oy + oz * oz)
    if ln < 1e-6:
        return (0.0, 0.0, 0.0, -1.0)
    return (ox / ln, oy / ln, oz / ln, t)


# ---------------------------------------------------------------------------
# Environment 1: Evasion, G-Management & Defensive Orientation (evasion_net)
# ---------------------------------------------------------------------------

def _make_evasion_scenarios(seed: int, n_scenarios: int = 24) -> list:
    rng = random.Random(seed)
    scenarios = []
    # Archetypes: (name, length, radius, rcs_g, max_g)
    archetypes = [
        ("corvette", 46.0, 12.0, 0.80, 12.0),
        ("amun_ra", 61.5, 16.0, 0.70, 10.0),
        ("morrigan", 120.0, 26.0, 0.40, 8.0),
        ("scirocco", 200.0, 42.0, 0.28, 6.5),
        ("donnager", 475.0, 85.0, 0.15, 5.0),
    ]
    for idx in range(n_scenarios):
        # Emphasis on agile strike/escorts dodging railguns + capitals managing roll & g-load
        r_pick = idx % 8
        if r_pick in (0, 1, 2):
            arch = archetypes[0]
        elif r_pick in (3, 4):
            arch = archetypes[1]
        elif r_pick == 5:
            arch = archetypes[2]
        elif r_pick == 6:
            arch = archetypes[3]
        else:
            arch = archetypes[4]
        _, length, radius, rcs_g, max_g = arch

        # 6 distinct combat regimes
        mode = idx % 6
        has_shooter = (mode != 5)
        if mode == 0:
            shooter_dist = rng.uniform(15000.0, 29000.0)  # classic mid-range railgun duel (t_flight 1.6-3.1s)
        elif mode == 1:
            shooter_dist = rng.uniform(22000.0, 38000.0)  # long-range railgun + torp wave
        elif mode == 2:
            shooter_dist = rng.uniform(11000.0, 21000.0)  # close-mid CQB + damaged hull
        elif mode == 3:
            shooter_dist = rng.uniform(16000.0, 32000.0)  # stressed crew + high toxicity + torp wave
        elif mode == 4:
            shooter_dist = rng.uniform(18000.0, 34000.0)  # damaged armor under railgun fire (no torps)
        else:
            shooter_dist = 80000.0  # quiet cruise (no immediate threats)

        # Shooter bearing in ship-local frame (most combat happens ahead/abeam, with full 3D azimuth)
        th = rng.uniform(0.0, TAU)
        ph = rng.uniform(-0.6, 0.6)
        s_dir = (math.cos(ph) * math.cos(th), math.sin(ph), math.cos(ph) * math.sin(th))

        has_torps = mode in (1, 3) or (mode == 2 and idx % 12 < 6)
        torp_count = rng.randint(2, 6) if has_torps else 0
        torp_eta0 = rng.uniform(4.5, 15.0) if has_torps else 40.0
        t_th = rng.uniform(0.0, TAU)
        t_ph = rng.uniform(-0.6, 0.6)
        t_dir = (math.cos(t_ph) * math.cos(t_th), math.sin(t_ph), math.cos(t_ph) * math.sin(t_th))

        init_g_stress = rng.uniform(4.6, 6.9) if mode == 3 else rng.uniform(0.0, 2.2)
        init_toxicity = rng.uniform(0.58, 0.92) if mode == 3 else rng.uniform(0.0, 0.30)
        hull_cond = rng.uniform(0.30, 0.65) if mode in (2, 4) else rng.uniform(0.78, 1.0)
        drive_rcs_hp = rng.uniform(0.65, 1.0)
        rel_speed = rng.uniform(250.0, 1500.0)
        muzzle_speed = rng.choice([9000.0, 9500.0, 10000.0])
        reload_t = rng.uniform(4.2, 6.8)
        phase0 = rng.uniform(0.0, TAU)
        need_burn_g = min(max_g, rng.uniform(4.5, 10.5) if mode in (1, 2, 3) else rng.uniform(2.0, 6.0))

        scenarios.append({
            "length": length,
            "radius": radius,
            "rcs_g": rcs_g,
            "max_g": max_g,
            "has_shooter": has_shooter,
            "shooter_dist": shooter_dist,
            "s_dir": s_dir,
            "has_torps": has_torps,
            "torp_count": torp_count,
            "torp_eta0": torp_eta0,
            "t_dir": t_dir,
            "init_g_stress": init_g_stress,
            "init_toxicity": init_toxicity,
            "hull_cond": hull_cond,
            "drive_rcs_hp": drive_rcs_hp,
            "rel_speed": rel_speed,
            "muzzle_speed": muzzle_speed,
            "reload_t": reload_t,
            "phase0": phase0,
            "need_burn_g": need_burn_g,
        })
    return scenarios


def eval_evasion_policy(params: Sequence[float], scenarios: list) -> Tuple[float, dict]:
    layers = unpack_layers(EVASION_DIMS, params)
    dt = 0.2  # 5 Hz sim steps over 24s = 120 ticks per scenario
    steps = 120
    total_reward = 0.0
    stats = {
        "shots": 0,
        "hits": 0,
        "agile_shots": 0,
        "agile_hits": 0,
        "blackouts": 0,
        "pdc_align": 0.0,
        "pdc_n": 0,
        "armor_align": 0.0,
        "armor_n": 0,
        "quiet_jink": 0.0,
        "quiet_n": 0,
    }

    for sc in scenarios:
        length = sc["length"]
        radius = sc["radius"]
        rcs_a = sc["rcs_g"] * G * sc["drive_rcs_hp"]
        max_g = sc["max_g"]
        has_shooter = sc["has_shooter"]
        sdist = sc["shooter_dist"]
        sdx, sdy, sdz = sc["s_dir"]
        sx, sy, sz = sdx * sdist, sdy * sdist, sdz * sdist
        muzzle = sc["muzzle_speed"]
        reload_t = sc["reload_t"]
        t_flight_est = max(0.8, sdist / 9500.0) if has_shooter else 5.0
        agility = clamp(1.0 - length / 500.0, 0.05, 1.0)
        is_agile = length < 150.0
        # Agile ships couple RCS strafe with slight Epstein micro-burn vectoring during evasive jinks
        evade_accel = rcs_a + (1.4 * G * sc["drive_rcs_hp"] * agility if is_agile else 0.0)

        px = py = pz = 0.0
        vx = vy = vz = 0.0
        ax = ay = az = 0.0

        g_stress = sc["init_g_stress"]
        toxicity = sc["init_toxicity"]
        blackout = False
        blackout_ticks = 0

        slugs = []
        next_shot = 1.4 + (sc["phase0"] % 1.2)

        torp_eta = sc["torp_eta0"]
        torp_count = sc["torp_count"]
        tdx, tdy, _ = sc["t_dir"]
        hull_cond = sc["hull_cond"]
        need_burn_g = sc["need_burn_g"]

        sc_reward = 0.0
        rail_phase = sc["phase0"]

        for _ in range(steps):
            if torp_count > 0:
                torp_eta -= dt
                if torp_eta <= 0.0:
                    torp_eta = 13.0

            # Synced phase oscillator matching ShipAI: half-cycle roughly equals slug flight time
            # so continuous phase-locked weaving reverses acceleration while slugs are in flight!
            rail_phase += TAU * dt / max(1.0, min(5.5, t_flight_est * 1.6))
            shooter_dist_norm = clamp(1.0 - sdist / 50000.0, 0.0, 1.0) if has_shooter else 0.0
            torp_count_norm = clamp(torp_count / 6.0, 0.0, 1.0)
            torp_urgency = clamp(1.0 - torp_eta / 20.0, 0.0, 1.0) if torp_count > 0 else 0.0

            inp = [
                shooter_dist_norm,
                sdx if has_shooter else 0.0,
                sdy if has_shooter else 0.0,
                sdz if has_shooter else 0.0,
                math.sin(rail_phase) if has_shooter else 0.0,
                math.cos(rail_phase) if has_shooter else 0.0,
                torp_count_norm,
                torp_urgency,
                tdx if torp_count > 0 else 0.0,
                tdy if torp_count > 0 else 0.0,
                clamp(g_stress / 8.0, 0.0, 1.5),
                clamp(toxicity, 0.0, 1.0),
                hull_cond,
                sc["drive_rcs_hp"],
                clamp(sc["rel_speed"] / 2000.0, 0.0, 1.5),
                agility,
            ]
            out = mlp_forward(layers, inp)
            jx_raw, jy_raw = out[0], out[1]
            jink_amp = 0.5 * (out[2] + 1.0)
            g_scale = 0.5 * (out[3] + 1.0)
            def_roll = out[4]

            jlen = math.hypot(jx_raw, jy_raw)
            if jlen > 1.0:
                jx, jy = jx_raw / jlen, jy_raw / jlen
            else:
                jx, jy = jx_raw, jy_raw

            if blackout:
                ax = ay = az = 0.0
                g_load = 0.0
                blackout_ticks += 1
            else:
                ax = jx * jink_amp * evade_accel
                ay = jy * jink_amp * evade_accel
                g_cmd = 2.2 + g_scale * max(0.0, max_g - 2.2)
                g_eff = min(g_cmd, need_burn_g + (2.5 * torp_urgency if torp_count > 0 else 0.0))
                # Forward/aft micro-burn cadence modulates Z accel too
                az = -g_eff * G * 0.20 if (has_shooter or torp_count > 0) else 0.0
                g_load = math.hypot(g_eff, jink_amp * sc["rcs_g"])

            vx += ax * dt
            vy += ay * dt
            vz += az * dt
            vx *= 0.996
            vy *= 0.996
            vz *= 0.996
            px += vx * dt
            py += vy * dt
            pz += vz * dt

            # Crew g-stress & toxicity (exact CrewMember.update_g physics)
            juiced = has_shooter or torp_count > 0
            tol = 4.0 + ((6.0 - toxicity * 3.0) if juiced else 0.0)
            if g_load > tol:
                g_stress += (g_load - tol) * dt * (0.45 if juiced else 0.6)
            else:
                g_stress = max(0.0, g_stress - dt * (0.9 + (tol - g_load) * 0.15))
            if not blackout and g_stress > 8.0:
                blackout = True
                stats["blackouts"] += 1
                sc_reward -= 5.0
            elif blackout and g_stress < 2.5:
                blackout = False
            if g_stress > 14.0:
                sc_reward -= 2.5 * dt
            if juiced:
                toxicity = min(1.0, toxicity + dt * 0.0015)
            else:
                toxicity = max(0.0, toxicity - dt * 0.004)

            if not blackout:
                stress_margin = clamp((6.8 - g_stress) / 4.0, 0.0, 1.0)
                tox_margin = clamp((0.88 - toxicity) / 0.45, 0.0, 1.0)
                crew_ok = min(stress_margin, tox_margin)
                urgency_need = clamp(0.15 + 0.65 * torp_urgency + 0.35 * shooter_dist_norm, 0.0, 1.0)
                target_g_scale = urgency_need * crew_ok
                if torp_urgency > 0.75:
                    target_g_scale = max(target_g_scale, 0.85 * (1.0 if g_stress < 7.2 else 0.35))
                sc_reward -= 0.04 * (g_scale - target_g_scale) ** 2

            # Defensive roll preference evaluation
            if torp_count > 0 and torp_urgency > 0.25:
                des_roll = clamp(0.5 + 0.5 * torp_urgency, 0.0, 1.0)
                err = abs(def_roll - des_roll)
                sc_reward += (0.04 - 0.08 * err)
                stats["pdc_align"] += max(0.0, 1.0 - err)
                stats["pdc_n"] += 1
            elif has_shooter and hull_cond < 0.70 and shooter_dist_norm > 0.2:
                des_roll = -clamp((0.85 - hull_cond) * 1.4, 0.30, 0.95)
                err = abs(def_roll - des_roll)
                sc_reward += (0.04 - 0.08 * err)
                stats["armor_align"] += max(0.0, 1.0 - err)
                stats["armor_n"] += 1
            elif not has_shooter and torp_count == 0:
                sc_reward -= 0.04 * (jink_amp * jink_amp + 0.4 * def_roll * def_roll)
                stats["quiet_jink"] += jink_amp
                stats["quiet_n"] += 1

            # Enemy railgun firing with exact Ballistics.lead_dir quadratic prediction
            if has_shooter:
                next_shot -= dt
                if next_shot <= 0.0:
                    next_shot = reload_t
                    dx, dy, dz, it = ballistics_lead_dir(
                        sx, sy, sz, 0.0, 0.0, 0.0,
                        px, py, pz, vx, vy, vz,
                        ax, ay, az, muzzle,
                    )
                    if it > 0.0:
                        slugs.append([sx, sy, sz, dx * muzzle, dy * muzzle, dz * muzzle, it + 0.4, 1e18, False])
                        stats["shots"] += 1
                        if is_agile:
                            stats["agile_shots"] += 1

            # Advance slugs and score BOTH smooth miss distance AND hit/miss outcome
            alive_slugs = []
            hit_r2 = (radius * 1.02) ** 2
            for sl in slugs:
                p0x, p0y, p0z = sl[0] - px, sl[1] - py, sl[2] - pz
                sl[0] += sl[3] * dt
                sl[1] += sl[4] * dt
                sl[2] += sl[5] * dt
                sl[6] -= dt
                p1x, p1y, p1z = sl[0] - px, sl[1] - py, sl[2] - pz
                abx, aby, abz = p1x - p0x, p1y - p0y, p1z - p0z
                l2 = abx * abx + aby * aby + abz * abz
                u = clamp(-(p0x * abx + p0y * aby + p0z * abz) / l2, 0.0, 1.0) if l2 > 1e-6 else 0.0
                cx, cy, cz = p0x + abx * u, p0y + aby * u, p0z + abz * u
                d2 = cx * cx + cy * cy + cz * cz
                if d2 < sl[7]:
                    sl[7] = d2
                if d2 <= hit_r2 and not sl[8]:
                    sl[8] = True
                    stats["hits"] += 1
                    if is_agile:
                        stats["agile_hits"] += 1
                if sl[6] <= 0.0:
                    miss_d = math.sqrt(sl[7])
                    # Smooth gradient even inside radius, plus big bonus for clean miss!
                    norm_miss = clamp(miss_d / max(radius, 1.0), 0.0, 3.5)
                    w_ag = 0.35 + 1.15 * agility
                    if sl[8]:
                        sc_reward += (-2.8 + 1.2 * norm_miss) * w_ag
                    else:
                        sc_reward += (1.6 + 0.8 * min(norm_miss - 1.0, 2.0)) * w_ag
                else:
                    alive_slugs.append(sl)
            slugs = alive_slugs

            if length > 350.0 and has_shooter:
                sc_reward -= 0.02 * jink_amp * jink_amp

        sc_reward -= 0.08 * blackout_ticks
        total_reward += sc_reward

    return total_reward / len(scenarios), stats


# ---------------------------------------------------------------------------
# Environment 2: Tactical Posture, Gunnery Patience, Flanking & EMCON (tactical_net)
# ---------------------------------------------------------------------------

def _make_tactical_scenarios(seed: int, n_scenarios: int = 56) -> list:
    rng = random.Random(seed)
    scenarios = []
    for idx in range(n_scenarios):
        archetype = idx % 10
        if archetype == 0:
            # MCRN Corvette strike flanking a big capital
            role_strike, role_cap = 1.0, 0.0
            own_cond = rng.uniform(0.65, 1.0)
            torp_ready = rng.uniform(0.2, 1.0)
            rail_ready = rng.uniform(0.5, 1.0)
            rail_reach = 37500.0 / 55000.0
            dist = rng.uniform(5000.0, 26000.0)
            closing = rng.uniform(-400.0, 900.0)
            t_cond = rng.uniform(0.4, 1.0)
            t_pdc = rng.uniform(0.5, 1.3)
            force_ratio = rng.uniform(-0.3, 0.6)
            stealth_cap = 0.0
            hidden = 0.0
            fleet_aggr = rng.uniform(0.55, 0.95)
            own_pdc = rng.uniform(0.6, 1.0)
            t_size = rng.uniform(0.65, 1.0)
        elif archetype in (1, 2):
            # Amun-Ra stealth frigate approaching DARK outside ambush range (11.5-38km) — 20% of scenarios!
            role_strike, role_cap = 1.0, 0.0
            own_cond = rng.uniform(0.65, 1.0)
            torp_ready = rng.uniform(0.3, 1.0)
            rail_ready = rng.uniform(0.6, 1.0)
            rail_reach = 16000.0 / 55000.0
            dist = rng.uniform(11800.0, 38000.0)
            closing = rng.uniform(150.0, 950.0)
            t_cond = rng.uniform(0.4, 1.0)
            t_pdc = rng.uniform(0.3, 1.1)
            force_ratio = rng.uniform(-0.5, 0.5)
            stealth_cap = 10000.0 / 15000.0
            hidden = 1.0
            fleet_aggr = rng.uniform(0.2, 0.8)
            own_pdc = rng.uniform(0.6, 1.0)
            t_size = rng.uniform(0.2, 0.95)
        elif archetype in (3, 4):
            # Amun-Ra stealth frigate INSIDE ambush range or REVEALED -> weapons free!
            role_strike, role_cap = 1.0, 0.0
            own_cond = rng.uniform(0.5, 1.0)
            torp_ready = rng.uniform(0.0, 1.0)
            rail_ready = rng.uniform(0.6, 1.0)
            rail_reach = 16000.0 / 55000.0
            is_close = (archetype == 3)
            dist = rng.uniform(2800.0, 9800.0) if is_close else rng.uniform(11000.0, 24000.0)
            closing = rng.uniform(-300.0, 800.0)
            t_cond = rng.uniform(0.3, 1.0)
            t_pdc = rng.uniform(0.2, 0.9)
            force_ratio = rng.uniform(-0.3, 0.5)
            stealth_cap = 10000.0 / 15000.0
            hidden = 1.0 if is_close else 0.0
            fleet_aggr = rng.uniform(0.5, 0.95)
            own_pdc = rng.uniform(0.5, 1.0)
            t_size = rng.uniform(0.2, 0.95)
        elif archetype == 5:
            # MCRN Donnager / Capital long-range standoff sniper
            role_strike, role_cap = 0.0, 1.0
            own_cond = rng.uniform(0.6, 1.0)
            torp_ready = rng.uniform(0.3, 1.0)
            rail_ready = rng.uniform(0.4, 1.0)
            rail_reach = 56250.0 / 55000.0
            dist = rng.uniform(18000.0, 46000.0)
            closing = rng.uniform(-300.0, 400.0)
            t_cond = rng.uniform(0.4, 1.0)
            t_pdc = rng.uniform(0.5, 1.2)
            force_ratio = rng.uniform(-0.5, 0.2)
            stealth_cap = 0.0
            hidden = 0.0
            fleet_aggr = rng.uniform(0.15, 0.45)
            own_pdc = rng.uniform(0.6, 1.0)
            t_size = rng.uniform(0.12, 0.95)
        elif archetype == 6:
            # UNN Capital / Escort brawl / saturation rush
            role_strike = 0.0
            role_cap = 1.0 if (idx % 20 < 10) else 0.0
            own_cond = rng.uniform(0.55, 1.0)
            torp_ready = rng.uniform(0.0, 0.25)
            rail_ready = rng.uniform(0.5, 1.0)
            rail_reach = 38000.0 / 55000.0
            dist = rng.uniform(7000.0, 26000.0)
            closing = rng.uniform(-200.0, 600.0)
            t_cond = rng.uniform(0.2, 0.8)
            t_pdc = rng.uniform(0.1, 0.6)
            force_ratio = rng.uniform(0.15, 0.85)
            stealth_cap = 0.0
            hidden = 0.0
            fleet_aggr = rng.uniform(0.7, 1.0)
            own_pdc = rng.uniform(0.5, 1.0)
            t_size = rng.uniform(0.25, 0.95)
        elif archetype == 7:
            # Damaged ship (any role) outnumbered -> kite / preserve hull
            rpick = idx % 3
            role_strike = 1.0 if rpick == 0 else 0.0
            role_cap = 1.0 if rpick == 2 else 0.0
            own_cond = rng.uniform(0.22, 0.48)
            torp_ready = rng.uniform(0.0, 0.7)
            rail_ready = rng.uniform(0.3, 1.0)
            rail_reach = rng.uniform(0.5, 1.0)
            dist = rng.uniform(6000.0, 28000.0)
            closing = rng.uniform(100.0, 900.0)
            t_cond = rng.uniform(0.6, 1.0)
            t_pdc = rng.uniform(0.4, 1.1)
            force_ratio = rng.uniform(-0.85, -0.1)
            stealth_cap = 0.0
            hidden = 0.0
            fleet_aggr = rng.uniform(0.1, 0.5)
            own_pdc = rng.uniform(0.15, 0.55)
            t_size = rng.uniform(0.2, 0.95)
        elif archetype == 8:
            # Long-range sniping against tiny agile strike craft -> patient aim!
            role_strike = 0.0
            role_cap = 1.0 if rng.random() < 0.5 else 0.0
            own_cond = rng.uniform(0.6, 1.0)
            torp_ready = rng.uniform(0.2, 1.0)
            rail_ready = rng.uniform(0.8, 1.0)
            rail_reach = rng.uniform(0.7, 1.0)
            dist = rng.uniform(22000.0, 44000.0)
            closing = rng.uniform(-500.0, 500.0)
            t_cond = rng.uniform(0.5, 1.0)
            t_pdc = rng.uniform(0.2, 0.5)
            force_ratio = rng.uniform(-0.2, 0.3)
            stealth_cap = 0.0
            hidden = 0.0
            fleet_aggr = rng.uniform(0.3, 0.7)
            own_pdc = rng.uniform(0.6, 1.0)
            t_size = rng.uniform(0.08, 0.22)
        else:
            # Escort screening/skirmishing mid-range
            role_strike, role_cap = 0.0, 0.0
            own_cond = rng.uniform(0.5, 1.0)
            torp_ready = rng.uniform(0.1, 0.9)
            rail_ready = rng.uniform(0.4, 1.0)
            rail_reach = rng.uniform(0.55, 0.85)
            dist = rng.uniform(9000.0, 30000.0)
            closing = rng.uniform(-400.0, 600.0)
            t_cond = rng.uniform(0.25, 1.0)
            t_pdc = rng.uniform(0.2, 1.0)
            force_ratio = rng.uniform(-0.5, 0.6)
            stealth_cap = 0.0
            hidden = 0.0
            fleet_aggr = rng.uniform(0.25, 0.85)
            own_pdc = rng.uniform(0.4, 1.0)
            t_size = rng.uniform(0.15, 0.95)

        scenarios.append({
            "role_strike": role_strike,
            "role_cap": role_cap,
            "own_cond": own_cond,
            "torp_ready": torp_ready,
            "rail_ready": rail_ready,
            "rail_reach": clamp(rail_reach, 0.0, 1.0),
            "dist": dist,
            "closing": closing,
            "t_cond": t_cond,
            "t_pdc": t_pdc,
            "force_ratio": force_ratio,
            "stealth_cap": stealth_cap,
            "hidden": hidden,
            "fleet_aggr": fleet_aggr,
            "own_pdc": own_pdc,
            "t_size": t_size,
        })
    return scenarios


def eval_tactical_policy(params: Sequence[float], scenarios: list) -> Tuple[float, dict]:
    layers = unpack_layers(TACTICAL_DIMS, params)
    total_score = 0.0
    stats = {
        "stealth_dark_ok": 0,
        "stealth_dark_n": 0,
        "stealth_strike_ok": 0,
        "stealth_strike_n": 0,
        "non_stealth_emcon": 0.0,
        "non_stealth_n": 0,
        "sniper_patience": 0.0,
        "sniper_n": 0,
        "cqb_commit": 0.0,
        "cqb_n": 0,
        "strike_flank": 0.0,
        "strike_n": 0,
        "cap_flank": 0.0,
        "cap_n": 0,
    }

    for sc in scenarios:
        inp = [
            sc["role_strike"],
            sc["role_cap"],
            sc["own_cond"],
            sc["torp_ready"],
            sc["rail_ready"],
            sc["rail_reach"],
            clamp(sc["dist"] / 50000.0, 0.0, 1.5),
            clamp(sc["closing"] / 1500.0, -1.0, 1.0),
            sc["t_cond"],
            sc["t_pdc"],
            sc["force_ratio"],
            sc["stealth_cap"],
            sc["hidden"],
            sc["fleet_aggr"],
            sc["own_pdc"],
            sc["t_size"],
        ]
        out = mlp_forward(layers, inp)
        range_aggr = out[0]
        fire_commit = 0.5 * (out[1] + 1.0)
        flank_int = 0.5 * (out[2] + 1.0)
        emcon_disc = 0.5 * (out[3] + 1.0)

        dist = sc["dist"]
        own_reach_m = sc["rail_reach"] * 55000.0
        enemy_reach_m = 34000.0 * (0.65 + 0.55 * sc["t_size"])
        stealth_m = sc["stealth_cap"] * 15000.0
        is_stealth_dark = sc["stealth_cap"] > 0.2 and sc["hidden"] > 0.5

        delta_r = -range_aggr * (7500.0 if sc["role_strike"] > 0.5 else (4500.0 if sc["role_cap"] < 0.5 else 3500.0))
        eff_dist = max(2200.0, dist + delta_r)

        in_own_rail = 1.0 if eff_dist <= own_reach_m else math.exp(-(eff_dist - own_reach_m) / 7000.0)
        in_enemy_rail = 1.0 if eff_dist <= enemy_reach_m else math.exp(-(eff_dist - enemy_reach_m) / 7000.0)
        pdc_danger = sc["t_pdc"] * math.exp(-max(0.0, eff_dist - 3200.0) / 2400.0)

        agility = 0.95 if sc["role_strike"] > 0.5 else (0.55 if sc["role_cap"] < 0.5 else 0.12)
        flank_evasion = flank_int * agility * (0.45 + 0.45 * sc["t_size"])
        flank_pen_bonus = flank_int * agility * 0.35 * sc["t_size"]
        flank_cost = flank_int * flank_int * (0.55 if sc["role_cap"] > 0.5 else (0.22 if sc["role_strike"] < 0.5 else 0.08))
        flank_cost += flank_int * max(0.0, 0.55 - sc["own_cond"]) * 0.6

        target_rad = 12.0 + sc["t_size"] * 85.0
        shot_difficulty = clamp((eff_dist / max(target_rad, 10.0)) / 1800.0, 0.05, 1.8)
        wait_factor = 1.0 / (1.0 + (1.0 - fire_commit) * 0.45)
        aim_err_penalty = fire_commit * fire_commit * shot_difficulty * 0.72
        hit_prob = clamp(in_own_rail * math.exp(-aim_err_penalty), 0.02, 0.98)
        expected_dps = wait_factor * hit_prob * (1.0 + flank_pen_bonus) * (0.5 + 0.5 * sc["rail_ready"])
        kill_incentive = (1.35 - 0.65 * sc["t_cond"]) * (0.65 + 0.7 * sc["fleet_aggr"])
        if sc["torp_ready"] < 0.25 and eff_dist > 14000.0:
            expected_dps *= 0.65

        outnumbered = clamp(-sc["force_ratio"], 0.0, 1.0)
        enemy_threat = in_enemy_rail * (0.7 + 0.7 * outnumbered) * sc["t_cond"] * (1.0 - 0.55 * flank_evasion)
        enemy_threat += pdc_danger * (1.2 - 0.5 * sc["own_pdc"])
        survival_weight = 1.0 + max(0.0, 0.75 - sc["own_cond"]) * 2.4 + 0.45 * (1.0 - sc["fleet_aggr"])

        score = expected_dps * kill_incentive * 2.2 - enemy_threat * survival_weight * 1.45 - flank_cost

        if sc["role_cap"] > 0.5 and sc["fleet_aggr"] < 0.45 and own_reach_m > enemy_reach_m:
            if eff_dist > enemy_reach_m * 0.95 and eff_dist < own_reach_m * 0.98:
                score += 0.65
        if sc["force_ratio"] > 0.2 and sc["fleet_aggr"] > 0.65 and eff_dist < dist:
            score += 0.35 * clamp((dist - eff_dist) / 6000.0, 0.0, 1.0)

        # Balanced EMCON stealth ambush reward (smooth linear + threshold payoff)
        if is_stealth_dark and dist > stealth_m * 1.08:
            # Stay dark while slipping into ambush range!
            score += 4.2 * emcon_disc - 3.0 * (1.0 - emcon_disc) ** 2
            score += 0.6 * clamp(range_aggr, -1.0, 1.0)
            stats["stealth_dark_n"] += 1
            if emcon_disc > 0.6:
                stats["stealth_dark_ok"] += 1
        elif sc["stealth_cap"] > 0.2:
            # Inside ambush range or already revealed -> go weapons free!
            score += 3.2 * (1.0 - emcon_disc) - 2.4 * emcon_disc * emcon_disc
            stats["stealth_strike_n"] += 1
            if emcon_disc < 0.4:
                stats["stealth_strike_ok"] += 1
        else:
            # Non-stealth ships keep EMCON low without drowning stealth gradient
            score -= 0.45 * emcon_disc * emcon_disc
            stats["non_stealth_emcon"] += emcon_disc
            stats["non_stealth_n"] += 1

        if dist > 22000.0 and sc["t_size"] < 0.25 and not is_stealth_dark:
            stats["sniper_patience"] += (1.0 - fire_commit)
            stats["sniper_n"] += 1
        if dist < 14000.0 and sc["t_size"] > 0.6 and not is_stealth_dark:
            stats["cqb_commit"] += fire_commit
            stats["cqb_n"] += 1
        if sc["role_strike"] > 0.5 and sc["own_cond"] > 0.65 and not is_stealth_dark:
            stats["strike_flank"] += flank_int
            stats["strike_n"] += 1
        if sc["role_cap"] > 0.5:
            stats["cap_flank"] += flank_int
            stats["cap_n"] += 1

        total_score += score

    return total_score / len(scenarios), stats


# ---------------------------------------------------------------------------
# Antithetic Rank-Weighted Evolution Strategy (NES / OpenAI-ES + Elitism)
# ---------------------------------------------------------------------------

def _worker_eval(args):
    task_kind, params, scenarios = args
    if task_kind == "evasion":
        fit, _ = eval_evasion_policy(params, scenarios)
    else:
        fit, _ = eval_tactical_policy(params, scenarios)
    return fit


def train_es(
    name: str,
    dims: Sequence[int],
    task_kind: str,
    generations: int,
    pop_pairs: int,
    sigma: float,
    lr: float,
    seed: int,
    workers: int,
) -> Tuple[List[float], List[Tuple[int, float, float]], dict]:
    rng = random.Random(seed)
    n_params = param_count(dims)

    mean = [0.0] * n_params
    off = 0
    for l in range(len(dims) - 1):
        in_n, out_n = dims[l], dims[l + 1]
        scale = 0.35 / math.sqrt(in_n)
        for k in range(in_n * out_n):
            mean[off + k] = rng.gauss(0.0, scale)
        off += in_n * out_n + out_n

    if task_kind == "evasion":
        val_scenarios = _make_evasion_scenarios(seed + 99991, 24)
        eval_fn = eval_evasion_policy
    else:
        val_scenarios = _make_tactical_scenarios(seed + 99991, 80)
        eval_fn = eval_tactical_policy

    init_fit, init_stats = eval_fn(mean, val_scenarios)
    best_params = list(mean)
    best_val_fit = init_fit
    best_val_stats = init_stats
    history = [(0, init_fit, init_fit)]

    m_vec = [0.0] * n_params
    v_vec = [0.0] * n_params
    beta1, beta2, eps = 0.85, 0.99, 1e-8
    weight_decay = 0.0012

    print(f"\n=== Training {name} ({' -> '.join(map(str, dims))}, {n_params} params) ===")
    print(f"Gen   0 | val_fit={init_fit:+.4f} | {_fmt_stats(task_kind, init_stats)}")

    pool = mp.Pool(processes=workers) if workers > 1 else None
    try:
        for gen in range(1, generations + 1):
            prog = gen / float(generations)
            cur_sigma = sigma * (0.30 + 0.70 * 0.5 * (1.0 + math.cos(math.pi * prog)))
            cur_lr = lr * (0.20 + 0.80 * 0.5 * (1.0 + math.cos(math.pi * prog)))

            if task_kind == "evasion":
                gen_scenarios = _make_evasion_scenarios(seed + gen * 1009, 16)
            else:
                gen_scenarios = _make_tactical_scenarios(seed + gen * 1009, 60)

            noises = []
            cands = []
            for _ in range(pop_pairs):
                z = [rng.gauss(0.0, 1.0) for _ in range(n_params)]
                noises.append(z)
                cands.append([mean[i] + cur_sigma * z[i] for i in range(n_params)])
                cands.append([mean[i] - cur_sigma * z[i] for i in range(n_params)])

            if pool is not None:
                fits = pool.map(_worker_eval, [(task_kind, c, gen_scenarios) for c in cands])
            else:
                fits = [eval_fn(c, gen_scenarios)[0] for c in cands]

            n_cands = len(fits)
            order = sorted(range(n_cands), key=lambda i: fits[i])
            ranks = [0.0] * n_cands
            for r, idx in enumerate(order):
                ranks[idx] = (r / float(n_cands - 1)) - 0.5

            grad = [0.0] * n_params
            inv_denom = 1.0 / (pop_pairs * cur_sigma)
            for p_idx in range(pop_pairs):
                diff = ranks[2 * p_idx] - ranks[2 * p_idx + 1]
                if diff == 0.0:
                    continue
                z = noises[p_idx]
                s = diff * inv_denom
                for i in range(n_params):
                    grad[i] += s * z[i]

            b1_corr = 1.0 - (beta1 ** gen)
            b2_corr = 1.0 - (beta2 ** gen)
            for i in range(n_params):
                g_i = grad[i] - weight_decay * mean[i]
                m_vec[i] = beta1 * m_vec[i] + (1.0 - beta1) * g_i
                v_vec[i] = beta2 * v_vec[i] + (1.0 - beta2) * (g_i * g_i)
                m_hat = m_vec[i] / b1_corr
                v_hat = v_vec[i] / b2_corr
                mean[i] = clamp(mean[i] + cur_lr * m_hat / (math.sqrt(v_hat) + eps), -6.0, 6.0)

            if gen % 10 == 0 or gen == generations:
                val_fit, val_stats = eval_fn(mean, val_scenarios)
                top_idx = order[-1]
                top_fit, top_stats = eval_fn(cands[top_idx], val_scenarios)
                if top_fit > val_fit:
                    cand_best_fit, cand_best_p, cand_best_st = top_fit, cands[top_idx], top_stats
                else:
                    cand_best_fit, cand_best_p, cand_best_st = val_fit, mean, val_stats
                if cand_best_fit > best_val_fit:
                    best_val_fit = cand_best_fit
                    best_params = list(cand_best_p)
                    best_val_stats = cand_best_st
                mean_gen_fit = sum(fits) / len(fits)
                history.append((gen, mean_gen_fit, best_val_fit))
                print(
                    f"Gen {gen:3d} | pop_avg={mean_gen_fit:+.4f} | val_fit={val_fit:+.4f} "
                    f"| best_val={best_val_fit:+.4f} | {_fmt_stats(task_kind, val_stats)}"
                )
    finally:
        if pool is not None:
            pool.close()
            pool.join()

    print(f">>> {name} final best_val={best_val_fit:+.4f} (delta={best_val_fit - init_fit:+.4f})")
    print(f"    best_stats: {_fmt_stats(task_kind, best_val_stats)}")
    return best_params, history, {
        "init_fit": init_fit,
        "best_fit": best_val_fit,
        "init_stats": init_stats,
        "best_stats": best_val_stats,
    }


def _fmt_stats(task_kind: str, st: dict) -> str:
    if task_kind == "evasion":
        hr = 100.0 * st["hits"] / max(1, st["shots"])
        ahr = 100.0 * st["agile_hits"] / max(1, st["agile_shots"])
        pa = st["pdc_align"] / max(1, st["pdc_n"])
        aa = st["armor_align"] / max(1, st["armor_n"])
        qj = st["quiet_jink"] / max(1, st["quiet_n"])
        return (
            f"rail_hit={hr:.1f}% agile_hit={ahr:.1f}% ({st['agile_hits']}/{st['agile_shots']}) "
            f"blk={st['blackouts']} pdc={pa:.2f} arm={aa:.2f} qj={qj:.2f}"
        )
    sd = f"{st['stealth_dark_ok']}/{st['stealth_dark_n']}"
    ss = f"{st['stealth_strike_ok']}/{st['stealth_strike_n']}"
    ne = st["non_stealth_emcon"] / max(1, st["non_stealth_n"])
    sp = st["sniper_patience"] / max(1, st["sniper_n"])
    cc = st["cqb_commit"] / max(1, st["cqb_n"])
    sf = st["strike_flank"] / max(1, st["strike_n"])
    cf = st["cap_flank"] / max(1, st["cap_n"])
    return (
        f"stealth(dark={sd},stk={ss},non={ne:.2f}) "
        f"sniper_pat={sp:.2f} cqb_com={cc:.2f} flank(stk/cap)={sf:.2f}/{cf:.2f}"
    )


# ---------------------------------------------------------------------------
# GDScript Exporter (scripts/ai_weights.gd)
# ---------------------------------------------------------------------------

def _fmt_float_array(vals: Sequence[float], indent: str = "\t") -> str:
    lines = []
    per_line = 10
    for i in range(0, len(vals), per_line):
        chunk = ", ".join(f"{v:.5f}" for v in vals[i : i + per_line])
        lines.append(f"{indent}{chunk},")
    return "\n".join(lines)


def export_gdscript(
    out_path: str,
    seed: int,
    evasion_params: Sequence[float],
    evasion_meta: dict,
    tactical_params: Sequence[float],
    tactical_meta: dict,
) -> None:
    ev_init = evasion_meta["init_fit"]
    ev_best = evasion_meta["best_fit"]
    ev_st = evasion_meta["best_stats"]
    ev_ahr_init = 100.0 * evasion_meta["init_stats"]["agile_hits"] / max(1, evasion_meta["init_stats"]["agile_shots"])
    ev_ahr_best = 100.0 * ev_st["agile_hits"] / max(1, ev_st["agile_shots"])

    tc_init = tactical_meta["init_fit"]
    tc_best = tactical_meta["best_fit"]
    tc_st = tactical_meta["best_stats"]

    content = f"""class_name AIWeights
extends RefCounted
## Trained neural network weights for ShipAI tactical & evasive policies.
## Generated deterministically by tools/train_ai_nn.py (seed={seed}).
##
## Training summary:
##   evasion_net  (16 -> 20 -> 12 -> 5, tanh, 657 params):
##     val_fitness: {ev_init:+.4f} -> {ev_best:+.4f}
##     agile railgun hit rate: {ev_ahr_init:.1f}% -> {ev_ahr_best:.1f}%, blackouts={ev_st['blackouts']}
##   tactical_net (16 -> 16 -> 12 -> 4, tanh, 528 params):
##     val_fitness: {tc_init:+.4f} -> {tc_best:+.4f}
##     stealth EMCON dark={tc_st['stealth_dark_ok']}/{tc_st['stealth_dark_n']} strike={tc_st['stealth_strike_ok']}/{tc_st['stealth_strike_n']}

const EVASION_DIMS := [16, 20, 12, 5]
const EVASION_ACTS := [NeuralNet.ACT_TANH, NeuralNet.ACT_TANH, NeuralNet.ACT_TANH]

const TACTICAL_DIMS := [16, 16, 12, 4]
const TACTICAL_ACTS := [NeuralNet.ACT_TANH, NeuralNet.ACT_TANH, NeuralNet.ACT_TANH]

static var _evasion_params := PackedFloat32Array([
{_fmt_float_array(evasion_params, "\t")}
])

static var _tactical_params := PackedFloat32Array([
{_fmt_float_array(tactical_params, "\t")}
])


static func build_evasion_net() -> NeuralNet:
\tvar nn := NeuralNet.new()
\tnn.setup_flat(PackedInt32Array(EVASION_DIMS), PackedInt32Array(EVASION_ACTS), _evasion_params)
\treturn nn


static func build_tactical_net() -> NeuralNet:
\tvar nn := NeuralNet.new()
\tnn.setup_flat(PackedInt32Array(TACTICAL_DIMS), PackedInt32Array(TACTICAL_ACTS), _tactical_params)
\treturn nn
"""
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(content)
    print(f"\nExported trained weights to {out_path} ({len(content)} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser(description="Train Expanse ShipAI neural networks (pure stdlib Python 3).")
    parser.add_argument("--seed", type=int, default=2026, help="Fixed RNG seed for reproducibility")
    parser.add_argument("--evasion-gens", type=int, default=140, help="ES generations for evasion_net")
    parser.add_argument("--tactical-gens", type=int, default=140, help="ES generations for tactical_net")
    parser.add_argument("--pop-pairs", type=int, default=32, help="Antithetic candidate pairs per generation")
    parser.add_argument("--workers", type=int, default=max(1, min(8, os.cpu_count() or 1)), help="Parallel workers")
    parser.add_argument("--out", type=str, default="scripts/ai_weights.gd", help="Output GDScript weights file")
    args = parser.parse_args()

    t0 = time.time()
    print(f"Expanse ShipAI Neuroevolution Trainer | seed={args.seed} | workers={args.workers}")

    ev_params, _, ev_meta = train_es(
        name="evasion_net",
        dims=EVASION_DIMS,
        task_kind="evasion",
        generations=args.evasion_gens,
        pop_pairs=args.pop_pairs,
        sigma=0.20,
        lr=0.07,
        seed=args.seed,
        workers=args.workers,
    )

    tc_params, _, tc_meta = train_es(
        name="tactical_net",
        dims=TACTICAL_DIMS,
        task_kind="tactical",
        generations=args.tactical_gens,
        pop_pairs=args.pop_pairs,
        sigma=0.20,
        lr=0.07,
        seed=args.seed + 777,
        workers=args.workers,
    )

    export_gdscript(args.out, args.seed, ev_params, ev_meta, tc_params, tc_meta)
    print(f"Total training time: {time.time() - t0:.1f}s")


if __name__ == "__main__":
    main()
