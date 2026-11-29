import Toybox.Lang;
import Toybox.Math;

//! Turns raw wrist accelerometer samples into individual chest compressions,
//! a live compression rate and an estimated compression depth.
//!
//! Algorithm (mirrored in tools/detector_sim.py - keep them in sync):
//!  1. |accel| - 1 g  -> dynamic acceleration, orientation independent
//!  2. 0.4-4 Hz band-pass -> one clean peak per compression
//!  3. adaptive-threshold peak detector with hysteresis and a 250 ms
//!     refractory period, parabolic interpolation for sub-sample timing
//!  4. rate  = 60000 / rolling median of the last 5 peak-to-peak intervals
//!  5. depth = double integration of the cycle between two peaks with
//!     mean/drift removal (a compression returns to where it started)
class CompressionDetector {

    const MIN_THRESHOLD = 1.2;      // m/s^2
    const ADAPT_FRACTION = 0.40;
    const MIN_INTERVAL_MS = 250;    // 240/min ceiling
    const MAX_CYCLE_MS = 1500;      // longer gap = pause, no depth estimate
    const RATE_WINDOW = 5;
    const MG_TO_MS2 = 0.00980665;

    private var _fs as Float;
    private var _dt as Float;
    private var _hpA as Float;
    private var _lpA as Float;

    private var _started as Boolean = false;
    private var _prevRaw as Float = 0.0;
    private var _hp as Float = 0.0;
    private var _lp as Float = 0.0;
    private var _y1 as Float = 0.0;
    private var _y2 as Float = 0.0;
    private var _armed as Boolean = true;
    private var _peakAvg as Float = 0.0;
    private var _sampleIdx as Number = 0;
    private var _lastPeakMs as Float = -1.0;

    private var _buf as Array<Float>;
    private var _bufCap as Number;
    private var _written as Number = 0;
    private var _intervals as Array<Float> = [] as Array<Float>;

    var count as Number = 0;
    var rate as Number = 0;
    var depthCm as Float = 0.0;

    function initialize(sampleRate as Number) {
        _fs = sampleRate.toFloat();
        _dt = 1.0 / _fs;
        var rcHp = 1.0 / (2.0 * Math.PI * 0.4);
        var rcLp = 1.0 / (2.0 * Math.PI * 4.0);
        _hpA = (rcHp / (rcHp + _dt)).toFloat();
        _lpA = (_dt / (rcLp + _dt)).toFloat();
        _bufCap = sampleRate * 3;
        _buf = new Array<Float>[_bufCap];
        for (var i = 0; i < _bufCap; i++) {
            _buf[i] = 0.0;
        }
    }

    //! Feed one batch of samples (milli-g). Returns the compressions found in
    //! this batch as [timeMs, depthCm (-1 if unknown), rate] triples.
    function addSamples(xs as Array<Number>, ys as Array<Number>, zs as Array<Number>) as Array {
        var events = [];
        var n = xs.size();
        if (ys.size() < n) { n = ys.size(); }
        if (zs.size() < n) { n = zs.size(); }
        for (var i = 0; i < n; i++) {
            var x = xs[i].toFloat();
            var y = ys[i].toFloat();
            var z = zs[i].toFloat();
            var mag = Math.sqrt(x * x + y * y + z * z);
            var ev = step(((mag - 1000.0) * MG_TO_MS2).toFloat());
            if (ev != null) {
                events.add(ev);
            }
        }
        return events;
    }

    private function step(a as Float) as Array? {
        var event = null;
        if (!_started) {
            _prevRaw = a;
            _started = true;
        }
        // band-pass: 1st order high-pass then 1st order low-pass
        _hp = _hpA * (_hp + a - _prevRaw);
        _prevRaw = a;
        _lp = _lp + _lpA * (_hp - _lp);
        var y0 = _lp;

        _buf[_written % _bufCap] = a;
        _written++;

        // forget the adaptive level after a pause so restarting is easy
        var nowMs = _sampleIdx * 1000.0 / _fs;
        if (_lastPeakMs >= 0 && nowMs - _lastPeakMs > MAX_CYCLE_MS) {
            _peakAvg = 0.0;
        }
        var thr = ADAPT_FRACTION * _peakAvg;
        if (thr < MIN_THRESHOLD) { thr = MIN_THRESHOLD; }

        if (_armed) {
            // local maximum at t-1 above threshold
            if (_y1 > thr && _y1 >= _y2 && _y1 > y0) {
                var denom = _y2 - 2.0 * _y1 + y0;
                var off = 0.0;
                if (denom != 0.0) {
                    off = 0.5 * (_y2 - y0) / denom;
                }
                var tMs = (_sampleIdx - 1 + off) * 1000.0 / _fs;
                if (_lastPeakMs < 0 || tMs - _lastPeakMs >= MIN_INTERVAL_MS) {
                    event = onPeak(tMs.toFloat(), _y1);
                    _armed = false;
                }
            }
        } else if (y0 < -0.5 * thr) {
            _armed = true;
        }

        _y2 = _y1;
        _y1 = y0;
        _sampleIdx++;
        return event;
    }

    private function onPeak(tMs as Float, height as Float) as Array {
        // robust running peak height: a single jolt can't blow up the threshold
        if (_peakAvg == 0.0) {
            _peakAvg = height;
        } else {
            var h = height;
            if (h > 2.0 * _peakAvg) { h = 2.0 * _peakAvg; }
            _peakAvg = 0.8 * _peakAvg + 0.2 * h;
        }

        var depth = -1.0;
        if (_lastPeakMs >= 0) {
            var interval = tMs - _lastPeakMs;
            if (interval <= MAX_CYCLE_MS) {
                _intervals.add(interval);
                if (_intervals.size() > RATE_WINDOW) {
                    _intervals = _intervals.slice(1, null);
                }
                rate = (60000.0 / median(_intervals) + 0.5).toNumber();

                // samples since the previous peak (the peak is detected one
                // sample late, so skip the newest sample)
                var n = (interval / 1000.0 * _fs + 0.5).toNumber();
                var have = _written < _bufCap ? _written : _bufCap;
                if (have > n && n >= 4) {
                    var seg = new Array<Float>[n];
                    var first = _written - 1 - n;
                    for (var k = 0; k < n; k++) {
                        seg[k] = _buf[(first + k) % _bufCap];
                    }
                    depth = estimateDepthCm(seg);
                    depthCm = depth;
                }
            } else {
                _intervals = [] as Array<Float>;
            }
        }
        count++;
        _lastPeakMs = tMs;
        return [tMs, depth, rate];
    }

    //! Double-integrate one compression cycle with periodic drift removal.
    private function estimateDepthCm(seg as Array<Float>) as Float {
        var n = seg.size();
        var mean = 0.0;
        for (var i = 0; i < n; i++) { mean += seg[i]; }
        mean = mean / n;

        var v = new Array<Float>[n];
        v[0] = 0.0;
        var vSum = 0.0;
        for (var i = 1; i < n; i++) {
            v[i] = v[i - 1] + 0.5 * (seg[i] + seg[i - 1] - 2.0 * mean) * _dt;
            vSum += v[i];
        }
        var vMean = vSum / n;

        var x = new Array<Float>[n];
        x[0] = 0.0;
        for (var i = 1; i < n; i++) {
            x[i] = x[i - 1] + 0.5 * (v[i] + v[i - 1] - 2.0 * vMean) * _dt;
        }
        // a compression ends where it started: remove residual linear drift
        var slope = (x[n - 1] - x[0]) / (n - 1);
        var lo = 0.0;
        var hi = 0.0;
        for (var i = 0; i < n; i++) {
            var xi = x[i] - slope * i;
            if (xi < lo) { lo = xi; }
            if (xi > hi) { hi = xi; }
        }
        // trapezoid integration at ~12 samples/cycle under-reads; scale back
        var k = Math.PI / n;
        var corr = k / Math.sin(k);
        var cm = ((hi - lo) * 100.0 * corr * corr).toFloat();
        return cm > 15.0 ? 15.0 : cm;
    }

    private function median(vals as Array<Float>) as Float {
        var s = vals.slice(0, null);
        // insertion sort, at most RATE_WINDOW elements
        for (var i = 1; i < s.size(); i++) {
            var key = s[i];
            var j = i - 1;
            while (j >= 0 && s[j] > key) {
                s[j + 1] = s[j];
                j--;
            }
            s[j + 1] = key;
        }
        var n = s.size();
        if (n % 2 == 1) {
            return s[n / 2];
        }
        return 0.5 * (s[n / 2 - 1] + s[n / 2]);
    }
}
