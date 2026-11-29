#!/usr/bin/env python3
"""
Reference implementation + simulator for the CPR compression detector.

This is a line-for-line Python mirror of source/CompressionDetector.mc so the
algorithm can be tested off-watch against synthetic CPR accelerometer traces.
If you change one, change the other.

Run:  python3 tools/detector_sim.py
"""
import math
import random

MG_TO_MS2 = 0.00980665          # milli-g -> m/s^2


class CompressionDetector:
    MIN_THRESHOLD = 1.2           # m/s^2, ignore anything weaker than this
    ADAPT_FRACTION = 0.40         # peak must exceed 40% of recent peak height
    MIN_INTERVAL_MS = 250         # 240/min hard ceiling
    MAX_CYCLE_MS = 1500           # longer than this = pause, no depth estimate
    RATE_WINDOW = 5               # intervals in the rolling median

    def __init__(self, sample_rate):
        self.fs = float(sample_rate)
        self.dt = 1.0 / self.fs
        rc_hp = 1.0 / (2 * math.pi * 0.4)
        rc_lp = 1.0 / (2 * math.pi * 4.0)
        self.hp_a = rc_hp / (rc_hp + self.dt)
        self.lp_a = self.dt / (rc_lp + self.dt)
        self.reset()

    def reset(self):
        self.prev_raw = 0.0
        self.hp = 0.0
        self.lp = 0.0
        self.y1 = 0.0             # filtered sample t-1
        self.y2 = 0.0             # filtered sample t-2
        self.armed = True
        self.peak_avg = 0.0
        self.sample_idx = 0
        self.last_peak_ms = -1.0
        self.segment = []
        self.intervals = []
        self.started = False
        # outputs
        self.count = 0
        self.rate = 0
        self.depth_cm = 0.0
        self.new_compressions = []    # (time_ms, depth_cm or None, rate)

    def add_samples(self, xs, ys, zs):
        for i in range(len(xs)):
            x, y, z = xs[i], ys[i], zs[i]
            mag = math.sqrt(x * x + y * y + z * z)
            self._step((mag - 1000.0) * MG_TO_MS2)

    def _step(self, a):
        if not self.started:
            self.prev_raw = a
            self.started = True
        # band-pass 0.4 - 4 Hz (1st order HP then 1st order LP)
        self.hp = self.hp_a * (self.hp + a - self.prev_raw)
        self.prev_raw = a
        self.lp = self.lp + self.lp_a * (self.hp - self.lp)
        y0 = self.lp

        self.segment.append(a)
        if len(self.segment) > int(self.fs * 3):
            self.segment.pop(0)

        # forget the adaptive level after a pause so restarting is easy
        now_ms = self.sample_idx * 1000.0 / self.fs
        if self.last_peak_ms >= 0 and now_ms - self.last_peak_ms > self.MAX_CYCLE_MS:
            self.peak_avg = 0.0
        thr = max(self.MIN_THRESHOLD, self.ADAPT_FRACTION * self.peak_avg)
        if self.armed:
            # local max at t-1 above threshold
            if self.y1 > thr and self.y1 >= self.y2 and self.y1 > y0:
                denom = self.y2 - 2 * self.y1 + y0
                off = 0.5 * (self.y2 - y0) / denom if denom != 0 else 0.0
                t_ms = (self.sample_idx - 1 + off) * 1000.0 / self.fs
                if self.last_peak_ms < 0 or t_ms - self.last_peak_ms >= self.MIN_INTERVAL_MS:
                    self._on_peak(t_ms, self.y1)
                    self.armed = False
        elif y0 < -0.5 * thr:
            self.armed = True

        self.y2 = self.y1
        self.y1 = y0
        self.sample_idx += 1

    def _on_peak(self, t_ms, height):
        # robust running peak height: a single jolt can't blow up the threshold
        if self.peak_avg == 0:
            self.peak_avg = height
        else:
            self.peak_avg = 0.8 * self.peak_avg + 0.2 * min(height, 2.0 * self.peak_avg)
        depth = None
        if self.last_peak_ms >= 0:
            interval = t_ms - self.last_peak_ms
            if interval <= self.MAX_CYCLE_MS:
                self.intervals.append(interval)
                if len(self.intervals) > self.RATE_WINDOW:
                    self.intervals.pop(0)
                self.rate = int(round(60000.0 / median(self.intervals)))
                # segment holds samples since previous peak (+1 sample of slack
                # because the peak is detected one sample late)
                n = int(round(interval / 1000.0 * self.fs))
                seg = self.segment[-(n + 1):-1] if len(self.segment) > n else None
                if seg and len(seg) >= 4:
                    depth = estimate_depth_cm(seg, self.dt)
                    self.depth_cm = depth
            else:
                self.intervals = []
        self.count += 1
        self.last_peak_ms = t_ms
        self.new_compressions.append((t_ms, depth, self.rate))


def median(vals):
    s = sorted(vals)
    n = len(s)
    return s[n // 2] if n % 2 else 0.5 * (s[n // 2 - 1] + s[n // 2])


def estimate_depth_cm(seg, dt):
    """Double-integrate one compression cycle with periodic drift removal."""
    n = len(seg)
    mean = sum(seg) / n
    v = [0.0] * n
    for i in range(1, n):
        v[i] = v[i - 1] + 0.5 * (seg[i] + seg[i - 1] - 2 * mean) * dt
    vmean = sum(v) / n
    x = [0.0] * n
    for i in range(1, n):
        x[i] = x[i - 1] + 0.5 * (v[i] + v[i - 1] - 2 * vmean) * dt
    # remove residual linear drift (x should return to start each cycle)
    slope = (x[n - 1] - x[0]) / (n - 1)
    lo = hi = 0.0
    for i in range(n):
        xi = x[i] - slope * i
        lo = min(lo, xi)
        hi = max(hi, xi)
    # trapezoid at ~12 samples/cycle under-reads a little; scale back up
    k = math.pi / n
    corr = (k / math.sin(k)) ** 2 if n > 2 else 1.0
    return min(15.0, (hi - lo) * 100.0 * corr)


# --------------------------------------------------------------------------
# Synthetic CPR
# --------------------------------------------------------------------------
def compression_shape(phase):
    """Displacement (0..1, 1 = deepest) over one cycle; push a bit faster than release."""
    duty = 0.45
    if phase < duty:
        return 0.5 - 0.5 * math.cos(math.pi * phase / duty)
    return 0.5 + 0.5 * math.cos(math.pi * (phase - duty) / (1 - duty))


def synth(fs, seconds, rate, depth_cm, noise_mg=40, tilt_deg=25, bias_mg=15,
          pauses=(), rate_jitter=0.03, depth_jitter=0.08, seed=1):
    rnd = random.Random(seed)
    hi_fs = 400
    n_hi = int(seconds * hi_fs)
    disp = [0.0] * n_hi
    t = 0.0
    truth = []
    phase = 0.0
    period = 60.0 / rate
    d = depth_cm / 100.0
    in_pause = False
    for i in range(n_hi):
        t = i / hi_fs
        paused = any(p0 <= t < p1 for p0, p1 in pauses) and phase < 0.02
        if paused:
            disp[i] = 0.0
            if not in_pause:
                in_pause = True
            phase = 0.0
            continue
        in_pause = False
        prev_phase = phase
        phase += (1.0 / hi_fs) / period
        if phase >= 1.0:
            phase -= 1.0
            period = 60.0 / rate * (1 + rnd.gauss(0, rate_jitter))
            d = depth_cm / 100.0 * (1 + rnd.gauss(0, depth_jitter))
        if prev_phase < 0.45 <= phase:
            truth.append((t, d * 100))
        disp[i] = -d * compression_shape(phase)
    # acceleration by finite differences
    acc = [0.0] * n_hi
    for i in range(1, n_hi - 1):
        acc[i] = (disp[i + 1] - 2 * disp[i] + disp[i - 1]) * hi_fs * hi_fs
    # sample into watch frame
    tilt = math.radians(tilt_deg)
    xs, ys, zs = [], [], []
    step = hi_fs // fs
    for i in range(0, n_hi, step):
        # average to emulate sensor anti-alias filter
        a = sum(acc[i:i + step]) / step
        vert_mg = 1000.0 + a / MG_TO_MS2 + bias_mg
        lateral = 60 * math.sin(2 * math.pi * 0.3 * i / hi_fs)  # slow rocking
        xs.append(int(vert_mg * math.sin(tilt) + lateral + rnd.gauss(0, noise_mg)))
        ys.append(int(rnd.gauss(0, noise_mg) + 0.3 * lateral))
        zs.append(int(vert_mg * math.cos(tilt) + rnd.gauss(0, noise_mg)))
    return xs, ys, zs, truth


def run_case(name, fs, rate, depth, **kw):
    xs, ys, zs, truth = synth(fs, 60, rate, depth, **kw)
    det = CompressionDetector(fs)
    # feed in 1-second batches like the watch does
    for i in range(0, len(xs), fs):
        det.add_samples(xs[i:i + fs], ys[i:i + fs], zs[i:i + fs])
    depths = [c[1] for c in det.new_compressions if c[1] is not None]
    rates = [c[2] for c in det.new_compressions if c[2]]
    mean_d = sum(depths) / len(depths) if depths else 0
    true_d = sum(t[1] for t in truth) / len(truth)
    mean_r = sorted(rates)[len(rates) // 2] if rates else 0
    ok_count = abs(det.count - len(truth)) <= max(2, 0.03 * len(truth))
    ok_rate = abs(mean_r - rate) <= 4
    ok_depth = abs(mean_d - true_d) <= 0.6
    status = "PASS" if (ok_count and ok_rate and ok_depth) else "FAIL"
    print(f"{status} {name:34s} fs={fs:3d} count {det.count:4d}/{len(truth):4d} "
          f"rate {mean_r:4d}/{rate:4d} depth {mean_d:4.1f}/{true_d:4.1f} cm")
    return status == "PASS"


if __name__ == "__main__":
    cases = [
        ("adult good 120 @5.5cm", 25, 120, 5.5, {}),
        ("adult good 110 @5.0cm", 25, 110, 5.0, {}),
        ("too slow 90 @5cm", 25, 90, 5.0, {}),
        ("too fast 140 @5cm", 25, 140, 5.0, {}),
        ("shallow 120 @3cm", 25, 120, 3.0, {}),
        ("deep 110 @7cm", 25, 110, 7.0, {}),
        ("with pauses (breaths)", 25, 115, 5.5, {"pauses": [(18, 24), (40, 45)]}),
        ("noisy, tilted 50deg", 25, 120, 5.5, {"noise_mg": 70, "tilt_deg": 50}),
        ("high sample rate 100Hz", 100, 120, 5.5, {}),
        ("50Hz", 50, 105, 5.0, {}),
    ]
    results = [run_case(n, fs, r, d, **kw) for n, fs, r, d, kw in cases]
    # still wrist: should count nothing
    xs, ys, zs, _ = synth(25, 30, 120, 0.0)
    det = CompressionDetector(25)
    det.add_samples(xs, ys, zs)
    still_ok = det.count == 0
    print(("PASS" if still_ok else "FAIL") + f" still wrist -> {det.count} false compressions")
    results.append(still_ok)
    print(f"\n{sum(results)}/{len(results)} passed")
    raise SystemExit(0 if all(results) else 1)
