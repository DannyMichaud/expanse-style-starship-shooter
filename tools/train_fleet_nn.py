#!/usr/bin/env python3
"""
Train the compact pure-GDScript neural fleet doctrine scorer for FleetTactics.

Pure Python 3 stdlib (zero external dependencies), deterministic fixed seed.
Architecture: 16 -> 20 (tanh) -> 12 (tanh) -> 6 (linear scores)
Plays:
  0: phalanx          (Wall of Battle / overlapping threat-axis PDC umbrella)
  1: pincer           (Hammer & Anvil / 3D dorsal-ventral-flank pincers)
  2: standoff         (MCRN Standoff Skirmish / kiting outside enemy gun reach)
  3: wolfpack         (Saturation Rush / aggressive multi-axis closing)
  4: ambush           (Stealth EMCON dark drift + main-line feint)
  5: withdraw_screen  (Covering Withdrawal / escort interposition rescue screen)

Usage:
  python3 tools/train_fleet_nn.py
  python3 tools/train_fleet_nn.py --emit-gd
"""

from __future__ import annotations

import math
import random
import sys
from typing import List, Tuple

SEED = 202604
N_IN = 16
H1 = 20
H2 = 12
N_OUT = 6

PLAY_NAMES = [
    "phalanx",
    "pincer",
    "standoff",
    "wolfpack",
    "ambush",
    "withdraw_screen",
]


def clamp(x: float, lo: float, hi: float) -> float:
    return lo if x < lo else (hi if x > hi else x)


def tanh(x: float) -> float:
    if x > 18.0:
        return 1.0
    if x < -18.0:
        return -1.0
    return math.tanh(x)


def softmax(xs: List[float], temp: float = 1.0) -> List[float]:
    m = max(xs)
    exps = [math.exp(clamp((x - m) / temp, -30.0, 30.0)) for x in xs]
    s = sum(exps)
    return [e / s for e in exps]


def sample_scenario(rng: random.Random) -> Tuple[List[float], List[float]]:
    """
    Generate a realistic Expanse naval battle state and compute the expected
    tactical utility vector for each of the 6 fleet plays.
    """
    # Sample correlated realistic fleet states (plus uniform exploration)
    archetype = rng.random()
    is_mcrn = 1.0 if rng.random() < 0.5 else -1.0

    if archetype < 0.20:
        # Early standoff / opening engagement
        force_ratio = rng.uniform(-0.35, 0.35)
        torp_ratio = rng.uniform(0.2, 1.0)
        enemy_torp_ratio = rng.uniform(0.2, 1.0)
        pdc_adv = rng.uniform(-0.4, 0.4)
        enemy_pdc_deg = rng.uniform(0.0, 0.25)
        own_cond = rng.uniform(0.35, 1.0)
        enemy_cond = rng.uniform(0.35, 1.0)
        range_norm = rng.uniform(0.1, 1.0)
        gun_reach_adv = rng.uniform(0.15, 0.85) if is_mcrn > 0 else rng.uniform(-0.85, 0.1)
        stealth_ready = rng.choice([0.0, 0.0, 0.5, 1.0]) if is_mcrn < 0 else 0.0
        strike_ratio = rng.uniform(0.15, 0.65)
        incoming_threat = rng.uniform(0.0, 0.65)
        crippled_ratio = rng.uniform(0.0, 0.15)
        enemy_closing = rng.uniform(-0.2, 0.9)
        tempo = rng.uniform(-1.0, -0.1)
    elif archetype < 0.38:
        # Stealth squadron scenario (UNN Amun-Ra / black-ops strike)
        is_mcrn = -1.0 if rng.random() < 0.85 else 1.0
        force_ratio = rng.uniform(-0.4, 0.4)
        torp_ratio = rng.uniform(-0.1, 1.0)
        enemy_torp_ratio = rng.uniform(-0.2, 1.0)
        pdc_adv = rng.uniform(-0.5, 0.4)
        enemy_pdc_deg = rng.uniform(0.0, 0.5)
        own_cond = rng.uniform(0.0, 1.0)
        enemy_cond = rng.uniform(0.0, 1.0)
        range_norm = rng.uniform(-0.3, 0.95)
        gun_reach_adv = rng.uniform(-0.8, 0.2)
        stealth_ready = rng.choice([0.5, 0.5, 1.0, 1.0])
        strike_ratio = rng.uniform(0.25, 0.6)
        incoming_threat = rng.uniform(0.0, 0.5)
        crippled_ratio = rng.uniform(0.0, 0.25)
        enemy_closing = rng.uniform(-0.5, 0.7)
        tempo = rng.uniform(-0.8, 0.3)
    elif archetype < 0.56:
        # Heavy incoming torpedo saturation / defensive pressure
        force_ratio = rng.uniform(-0.7, 0.2)
        torp_ratio = rng.uniform(-0.4, 0.8)
        enemy_torp_ratio = rng.uniform(0.1, 1.0)
        pdc_adv = rng.uniform(-0.7, 0.3)
        enemy_pdc_deg = rng.uniform(0.0, 0.4)
        own_cond = rng.uniform(-0.3, 0.8)
        enemy_cond = rng.uniform(0.0, 0.9)
        range_norm = rng.uniform(-0.5, 0.7)
        gun_reach_adv = rng.uniform(-0.6, 0.6)
        stealth_ready = 0.0 if rng.random() < 0.8 else 0.5
        strike_ratio = rng.uniform(0.0, 0.45)
        incoming_threat = rng.uniform(0.45, 1.0)
        crippled_ratio = rng.uniform(0.05, 0.5)
        enemy_closing = rng.uniform(0.0, 0.9)
        tempo = rng.uniform(-0.5, 0.7)
    elif archetype < 0.74:
        # Enemy weakened / PDCs degraded -> Wolfpack / Pincer exploitation
        force_ratio = rng.uniform(0.05, 1.0)
        torp_ratio = rng.uniform(-0.7, 0.9)
        enemy_torp_ratio = rng.uniform(-1.0, 0.3)
        pdc_adv = rng.uniform(0.0, 0.9)
        enemy_pdc_deg = rng.uniform(0.35, 1.0)
        own_cond = rng.uniform(-0.1, 0.95)
        enemy_cond = rng.uniform(-0.9, 0.25)
        range_norm = rng.uniform(-0.8, 0.5)
        gun_reach_adv = rng.uniform(-0.5, 0.7)
        stealth_ready = 0.0 if rng.random() < 0.85 else 0.5
        strike_ratio = rng.uniform(0.15, 0.75)
        incoming_threat = rng.uniform(0.0, 0.35)
        crippled_ratio = rng.uniform(0.0, 0.2)
        enemy_closing = rng.uniform(-0.8, 0.5)
        tempo = rng.uniform(0.0, 1.0)
    elif archetype < 0.88:
        # Fleet battered / crippled ships / reactor SCRAM -> Covering withdrawal
        force_ratio = rng.uniform(-1.0, 0.0)
        torp_ratio = rng.uniform(-0.9, 0.5)
        enemy_torp_ratio = rng.uniform(-0.3, 0.9)
        pdc_adv = rng.uniform(-0.9, 0.1)
        enemy_pdc_deg = rng.uniform(0.0, 0.5)
        own_cond = rng.uniform(-1.0, 0.05)
        enemy_cond = rng.uniform(-0.2, 0.9)
        range_norm = rng.uniform(-0.7, 0.6)
        gun_reach_adv = rng.uniform(-0.7, 0.5)
        stealth_ready = 0.0
        strike_ratio = rng.uniform(0.0, 0.45)
        incoming_threat = rng.uniform(0.2, 0.9)
        crippled_ratio = rng.uniform(0.28, 1.0)
        enemy_closing = rng.uniform(0.1, 1.0)
        tempo = rng.uniform(0.1, 1.0)
    else:
        # Broad uniform exploration across the full feature cube
        force_ratio = rng.uniform(-1.0, 1.0)
        torp_ratio = rng.uniform(-1.0, 1.0)
        enemy_torp_ratio = rng.uniform(-1.0, 1.0)
        pdc_adv = rng.uniform(-1.0, 1.0)
        enemy_pdc_deg = rng.uniform(0.0, 1.0)
        own_cond = rng.uniform(-1.0, 1.0)
        enemy_cond = rng.uniform(-1.0, 1.0)
        range_norm = rng.uniform(-1.0, 1.0)
        gun_reach_adv = rng.uniform(-1.0, 1.0)
        stealth_ready = rng.choice([0.0, 0.0, 0.5, 1.0])
        strike_ratio = rng.uniform(0.0, 0.8)
        incoming_threat = rng.uniform(0.0, 1.0)
        crippled_ratio = rng.uniform(0.0, 0.9)
        enemy_closing = rng.uniform(-1.0, 1.0)
        tempo = rng.uniform(-1.0, 1.0)

    x = [
        is_mcrn,
        force_ratio,
        torp_ratio,
        enemy_torp_ratio,
        pdc_adv,
        enemy_pdc_deg,
        own_cond,
        enemy_cond,
        range_norm,
        gun_reach_adv,
        stealth_ready,
        strike_ratio,
        incoming_threat,
        crippled_ratio,
        enemy_closing,
        tempo,
    ]

    # --- Compute Expanse naval tactical utility for each play ---
    own_torp_frac = 0.5 * (torp_ratio + 1.0)      # 0..1
    enemy_torp_frac = 0.5 * (enemy_torp_ratio + 1.0)
    own_cond_frac = 0.5 * (own_cond + 1.0)
    enemy_cond_frac = 0.5 * (enemy_cond + 1.0)
    dist_frac = 0.5 * (range_norm + 1.0)

    # 0. PHALANX (Wall of Battle / threat-axis PDC umbrella)
    # Shines when absorbing torpedo waves, defending capitals, or fighting at parity/slight deficit.
    u_phalanx = (
        0.35
        + 1.45 * incoming_threat
        + 0.65 * enemy_torp_frac
        - 0.45 * pdc_adv
        - 0.35 * force_ratio
        + 0.30 * (1.0 - strike_ratio)
        + 0.25 * max(0.0, enemy_closing)
        - 0.55 * enemy_pdc_deg
        - 0.45 * max(0.0, crippled_ratio - 0.35)
    )

    # 1. PINCER (Hammer & Anvil / 3D dorsal-ventral-flank pincers)
    # Shines with capable strike craft, healthy fleet, mid-range engagement, enemy not crushed yet.
    u_pincer = (
        0.20
        + 1.60 * strike_ratio
        + 0.45 * own_cond_frac
        + 0.35 * force_ratio
        + 0.35 * own_torp_frac
        + 0.40 * (1.0 - abs(dist_frac - 0.45) * 1.6)
        - 0.55 * incoming_threat
        - 0.80 * crippled_ratio
        + 0.20 * (1.0 - enemy_pdc_deg)
    )
    if strike_ratio < 0.12:
        u_pincer -= 0.90

    # 2. STANDOFF (MCRN Standoff Skirmish / Kiting)
    # Shines when outranging enemy railguns with magazines still stocked; falls off when dry.
    u_standoff = (
        -0.10
        + 0.85 * max(0.0, is_mcrn)
        + 1.30 * gun_reach_adv
        + 0.95 * own_torp_frac
        + 0.55 * dist_frac
        + 0.40 * max(0.0, enemy_closing)
        - 0.50 * max(0.0, -is_mcrn)
        - 0.60 * enemy_pdc_deg
        - 0.45 * crippled_ratio
    )
    if own_torp_frac < 0.18:
        u_standoff -= 1.35
    if gun_reach_adv < -0.15:
        u_standoff -= 0.70

    # 3. WOLFPACK (Saturation Rush / aggressive closing)
    # Shines when enemy PDCs are degraded, enemy weakened, UNN mass-brawl, or magazines low + healthy.
    u_wolfpack = (
        0.05
        + 1.35 * enemy_pdc_deg
        + 0.85 * force_ratio
        + 0.55 * (1.0 - enemy_cond_frac)
        + 0.45 * pdc_adv
        + 0.45 * max(0.0, -is_mcrn)
        + 0.35 * (1.0 - dist_frac)
        + 0.35 * max(0.0, tempo)
        - 0.70 * incoming_threat
        - 1.15 * crippled_ratio
        - 0.35 * max(0.0, gun_reach_adv) * own_torp_frac
    )
    if own_torp_frac < 0.22 and own_cond_frac > 0.45:
        u_wolfpack += 0.75

    # 4. AMBUSH (Stealth EMCON dark drift + main-line feint)
    # Requires hidden stealth vessels and enough separation to stage off-axis.
    if stealth_ready > 0.1:
        u_ambush = (
            0.40
            + 1.65 * stealth_ready
            + 0.75 * dist_frac
            + 0.35 * own_torp_frac
            + 0.25 * (1.0 - tempo * 0.5)
            - 0.55 * incoming_threat
            - 0.85 * crippled_ratio
        )
        if dist_frac < 0.22:
            u_ambush -= 1.10
    else:
        u_ambush = -2.20

    # 5. WITHDRAW_SCREEN (Covering Withdrawal / Rescue Screen)
    # Shines when cripples/SCRAMs mount, fleet condition is bad, or heavily outnumbered under fire.
    u_withdraw = (
        -0.65
        + 2.40 * crippled_ratio
        + 1.15 * (1.0 - own_cond_frac)
        - 0.85 * force_ratio
        + 0.55 * incoming_threat
        + 0.35 * max(0.0, enemy_closing)
        - 0.45 * enemy_pdc_deg
    )
    if crippled_ratio < 0.12 and own_cond_frac > 0.55:
        u_withdraw -= 0.95

    u = [u_phalanx, u_pincer, u_standoff, u_wolfpack, u_ambush, u_withdraw]
    # Center utilities so the network outputs clean zero-centered scores
    mean_u = sum(u) / N_OUT
    u = [v - mean_u for v in u]
    return x, u


class MLP:
    def __init__(self, rng: random.Random) -> None:
        s1 = math.sqrt(2.0 / (N_IN + H1))
        s2 = math.sqrt(2.0 / (H1 + H2))
        s3 = math.sqrt(2.0 / (H2 + N_OUT))
        self.w1 = [rng.gauss(0.0, s1) for _ in range(H1 * N_IN)]
        self.b1 = [0.0] * H1
        self.w2 = [rng.gauss(0.0, s2) for _ in range(H2 * H1)]
        self.b2 = [0.0] * H2
        self.w3 = [rng.gauss(0.0, s3) for _ in range(N_OUT * H2)]
        self.b3 = [0.0] * N_OUT

        # Adam moments
        self._m = {}
        self._v = {}
        self._t = 0
        for name in ("w1", "b1", "w2", "b2", "w3", "b3"):
            n = len(getattr(self, name))
            self._m[name] = [0.0] * n
            self._v[name] = [0.0] * n

    def forward(self, x: List[float]) -> Tuple[List[float], List[float], List[float]]:
        h1 = [0.0] * H1
        w1 = self.w1
        b1 = self.b1
        for i in range(H1):
            base = i * N_IN
            acc = b1[i]
            for j in range(N_IN):
                acc += w1[base + j] * x[j]
            h1[i] = tanh(acc)

        h2 = [0.0] * H2
        w2 = self.w2
        b2 = self.b2
        for i in range(H2):
            base = i * H1
            acc = b2[i]
            for j in range(H1):
                acc += w2[base + j] * h1[j]
            h2[i] = tanh(acc)

        out = [0.0] * N_OUT
        w3 = self.w3
        b3 = self.b3
        for i in range(N_OUT):
            base = i * H2
            acc = b3[i]
            for j in range(H2):
                acc += w3[base + j] * h2[j]
            out[i] = acc
        return h1, h2, out

    def train_batch(
        self,
        batch: List[Tuple[List[float], List[float]]],
        lr: float,
        weight_decay: float = 1e-4,
    ) -> Tuple[float, int]:
        gw1 = [0.0] * (H1 * N_IN)
        gb1 = [0.0] * H1
        gw2 = [0.0] * (H2 * H1)
        gb2 = [0.0] * H2
        gw3 = [0.0] * (N_OUT * H2)
        gb3 = [0.0] * N_OUT

        bs = len(batch)
        loss_sum = 0.0
        correct = 0
        inv_bs = 1.0 / bs

        for x, target in batch:
            h1, h2, out = self.forward(x)
            # Hybrid loss: MSE on centered tactical utility + soft KL on softmax policy
            p_pred = softmax(out, temp=0.65)
            p_tgt = softmax(target, temp=0.65)

            pred_best = max(range(N_OUT), key=lambda k: out[k])
            tgt_best = max(range(N_OUT), key=lambda k: target[k])
            if pred_best == tgt_best:
                correct += 1

            dout = [0.0] * N_OUT
            for k in range(N_OUT):
                diff = out[k] - target[k]
                loss_sum += 0.5 * diff * diff
                # KL contribution
                if p_tgt[k] > 1e-9:
                    loss_sum += 0.6 * p_tgt[k] * math.log(p_tgt[k] / max(p_pred[k], 1e-9))
                dout[k] = (diff + 0.6 * (p_pred[k] - p_tgt[k]) / 0.65) * inv_bs

            # Backprop layer 3
            dh2 = [0.0] * H2
            for k in range(N_OUT):
                dk = dout[k]
                gb3[k] += dk
                base = k * H2
                for j in range(H2):
                    gw3[base + j] += dk * h2[j]
                    dh2[j] += dk * self.w3[base + j]

            # Backprop layer 2
            dh1 = [0.0] * H1
            for i in range(H2):
                di = dh2[i] * (1.0 - h2[i] * h2[i])
                gb2[i] += di
                base = i * H1
                for j in range(H1):
                    gw2[base + j] += di * h1[j]
                    dh1[j] += di * self.w2[base + j]

            # Backprop layer 1
            for i in range(H1):
                di = dh1[i] * (1.0 - h1[i] * h1[i])
                gb1[i] += di
                base = i * N_IN
                for j in range(N_IN):
                    gw1[base + j] += di * x[j]

        self._t += 1
        b1_c = 1.0 - 0.9 ** self._t
        b2_c = 1.0 - 0.999 ** self._t
        grads = {"w1": gw1, "b1": gb1, "w2": gw2, "b2": gb2, "w3": gw3, "b3": gb3}
        for name, g in grads.items():
            param = getattr(self, name)
            m = self._m[name]
            v = self._v[name]
            wd = weight_decay if name.startswith("w") else 0.0
            for idx in range(len(param)):
                gi = g[idx] + wd * param[idx]
                mi = 0.9 * m[idx] + 0.1 * gi
                vi = 0.999 * v[idx] + 0.001 * gi * gi
                m[idx] = mi
                v[idx] = vi
                m_hat = mi / b1_c
                v_hat = vi / b2_c
                param[idx] -= lr * m_hat / (math.sqrt(v_hat) + 1e-8)

        return loss_sum * inv_bs, correct


def format_array(name: str, vals: List[float], per_line: int = 10) -> str:
    lines = [f"static var {name} := PackedFloat32Array(["]
    for i in range(0, len(vals), per_line):
        chunk = ", ".join(f"{v:.4f}" for v in vals[i : i + per_line])
        comma = "," if i + per_line < len(vals) else ""
        lines.append(f"\t{chunk}{comma}")
    lines.append("])")
    return "\n".join(lines)


def main() -> None:
    emit_gd = "--emit-gd" in sys.argv
    rng = random.Random(SEED)

    train_data = [sample_scenario(rng) for _ in range(3600)]
    val_data = [sample_scenario(rng) for _ in range(800)]

    # Verify play distribution in training set
    counts = [0] * N_OUT
    for _, u in train_data:
        counts[max(range(N_OUT), key=lambda k: u[k])] += 1

    net = MLP(rng)
    epochs = 45
    batch_size = 64

    if not emit_gd:
        print(f"[train_fleet_nn] seed={SEED} arch={N_IN}->{H1}->{H2}->{N_OUT} params={len(net.w1)+len(net.b1)+len(net.w2)+len(net.b2)+len(net.w3)+len(net.b3)}")
        print("[train_fleet_nn] play distribution:", {PLAY_NAMES[i]: counts[i] for i in range(N_OUT)})

    for ep in range(1, epochs + 1):
        rng.shuffle(train_data)
        lr = 0.012 * (0.94 ** (ep - 1))
        tr_loss = 0.0
        tr_corr = 0
        n_batches = 0
        for i in range(0, len(train_data), batch_size):
            batch = train_data[i : i + batch_size]
            bl, bc = net.train_batch(batch, lr)
            tr_loss += bl
            tr_corr += bc
            n_batches += 1

        if ep in (1, 5, 10, 20, 30, 45) and not emit_gd:
            val_corr = 0
            val_mse = 0.0
            per_play_ok = [0] * N_OUT
            per_play_tot = [0] * N_OUT
            for x, u in val_data:
                _, _, out = net.forward(x)
                pb = max(range(N_OUT), key=lambda k: out[k])
                tb = max(range(N_OUT), key=lambda k: u[k])
                per_play_tot[tb] += 1
                if pb == tb:
                    val_corr += 1
                    per_play_ok[tb] += 1
                val_mse += sum((out[k] - u[k]) ** 2 for k in range(N_OUT)) / N_OUT
            print(
                f"  epoch {ep:2d}: train_loss={tr_loss/n_batches:.4f} "
                f"train_acc={100.0*tr_corr/len(train_data):.1f}% "
                f"val_acc={100.0*val_corr/len(val_data):.1f}% "
                f"val_mse={val_mse/len(val_data):.4f}"
            )
            if ep == epochs:
                recalls = {
                    PLAY_NAMES[k]: f"{100.0*per_play_ok[k]/max(per_play_tot[k],1):.1f}%"
                    for k in range(N_OUT)
                }
                print("  val per-play accuracy:", recalls)

    if emit_gd:
        print("# --- Auto-generated by tools/train_fleet_nn.py (seed=%d) ---" % SEED)
        print(format_array("NN_W1", net.w1))
        print(format_array("NN_B1", net.b1))
        print(format_array("NN_W2", net.w2))
        print(format_array("NN_B2", net.b2))
        print(format_array("NN_W3", net.w3))
        print(format_array("NN_B3", net.b3))


if __name__ == "__main__":
    main()
