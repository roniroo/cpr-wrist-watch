import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

//! One CPR event: metronome, stopwatch, 2-minute alerts, compression
//! statistics and the final report.
class CprSession {

    // Guideline targets (AHA / ERC adult): 100-120 /min, 5-6 cm (2-2.4 in)
    const RATE_LOW = 100;
    const RATE_HIGH = 120;
    const DEPTH_LOW = 5.0;
    const DEPTH_HIGH = 6.0;

    const CYCLE_MS = 120000;          // 2 minutes
    const ALERT_SHOW_MS = 6000;
    const ON_CHEST_GAP_MS = 2000;     // gaps longer than this are hands-off time
    const PAUSE_SHOW_MS = 3000;       // sensor data arrives in ~1 s batches

    // --- live state, read by the views -----------------------------------
    var running as Boolean = false;
    var beatOn as Boolean = false;
    var sensorOk as Boolean = false;
    var bpm as Number = 120;
    var count as Number = 0;
    var rate as Number = 0;           // live measured rate, 0 = none yet
    var depthCm as Float = -1.0;      // live depth, -1 = none yet
    var cycle as Number = 1;          // which 2-minute block we're in
    var alertUntilMs as Number = 0;

    // --- internals ---------------------------------------------------------
    private var _timer as Timer.Timer?;
    private var _detector as CompressionDetector?;
    private var _tick as Number = 0;
    private var _startMs as Number = 0;
    private var _endMs as Number = 0;
    private var _startMoment as Time.Moment?;
    private var _nextAlertMs as Number = CYCLE_MS;
    private var _lastCompressionWallMs as Number = 0;
    private var _depthCal as Float = 1.0;

    // accumulated stats
    private var _rateN as Number = 0;
    private var _rateSum as Number = 0;
    private var _rateGood as Number = 0;
    private var _depthN as Number = 0;
    private var _depthSum as Float = 0.0;
    private var _depthGood as Number = 0;
    private var _depthShallow as Number = 0;
    private var _depthDeep as Number = 0;
    private var _onChestMs as Float = 0.0;
    private var _lastCompT as Float = -1.0;
    // per 2-minute block: [count, rateSum, rateN, depthSum, depthN]
    private var _blocks as Array = [];

    function initialize() {
    }

    function start() as Void {
        bpm = Settings.bpm;
        _depthCal = Settings.depthCal / 100.0;
        running = true;
        _startMs = System.getTimer();
        _startMoment = Time.now();
        _nextAlertMs = CYCLE_MS;
        _lastCompressionWallMs = _startMs;
        cycle = 1;
        _blocks = [[0, 0, 0, 0.0, 0]];

        startSensor();

        // metronome: tick twice per beat (beat + release) for the visual pulse
        var halfBeat = (30000.0 / bpm + 0.5).toNumber();
        _tick = 0;
        _timer = new Timer.Timer();
        (_timer as Timer.Timer).start(method(:onTick), halfBeat, true);
        onTick();

        if (Attention has :backlight) {
            try { Attention.backlight(true); } catch (e) { }
        }
    }

    function stop() as Dictionary {
        running = false;
        _endMs = System.getTimer();
        if (_timer != null) {
            (_timer as Timer.Timer).stop();
            _timer = null;
        }
        stopSensor();
        if (Settings.sound && Attention has :playTone) {
            Attention.playTone(Attention.TONE_STOP);
        }
        var report = buildReport();
        try {
            Application.Storage.setValue("lastReport", report as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);
        } catch (e) {
        }
        return report;
    }

    function elapsedMs() as Number {
        if (!running) { return _endMs - _startMs; }
        return System.getTimer() - _startMs;
    }

    //! ms until the next 2-minute mark
    function msToNextAlert() as Number {
        var left = _nextAlertMs - elapsedMs();
        return left < 0 ? 0 : left;
    }

    function alertActive() as Boolean {
        return System.getTimer() < alertUntilMs;
    }

    //! ms since the last detected compression, 0 while compressing
    function pausedMs() as Number {
        if (!sensorOk) { return 0; }
        var gap = System.getTimer() - _lastCompressionWallMs;
        return gap > PAUSE_SHOW_MS ? gap : 0;
    }

    // --- metronome / clock ---------------------------------------------------
    function onTick() as Void {
        var isBeat = (_tick % 2) == 0;
        _tick++;
        beatOn = isBeat;

        var alerting = false;
        if (elapsedMs() >= _nextAlertMs) {
            _nextAlertMs += CYCLE_MS;
            cycle++;
            _blocks.add([0, 0, 0, 0.0, 0]);
            alerting = true;
            twoMinuteAlert();
        }

        if (isBeat && !alerting) {
            if (Settings.sound && Attention has :playTone) {
                if (Attention has :ToneProfile) {
                    Attention.playTone({:toneProfile => [new Attention.ToneProfile(2600, 35)]});
                } else {
                    Attention.playTone(Attention.TONE_KEY);
                }
            }
            if (Settings.vibrate && Attention has :vibrate) {
                Attention.vibrate([new Attention.VibeProfile(70, 45)]);
            }
        }
        WatchUi.requestUpdate();
    }

    private function twoMinuteAlert() as Void {
        alertUntilMs = System.getTimer() + ALERT_SHOW_MS;
        // the 2-minute alert ignores the sound/vibrate toggles on purpose
        if (Attention has :vibrate) {
            Attention.vibrate([
                new Attention.VibeProfile(100, 400),
                new Attention.VibeProfile(0, 150),
                new Attention.VibeProfile(100, 400),
                new Attention.VibeProfile(0, 150),
                new Attention.VibeProfile(100, 400)
            ]);
        }
        if (Attention has :playTone) {
            Attention.playTone(Attention.TONE_ALARM);
        }
        if (Attention has :backlight) {
            try { Attention.backlight(true); } catch (e) { }
        }
    }

    // --- accelerometer ---------------------------------------------------
    private function startSensor() as Void {
        sensorOk = false;
        if (!(Sensor has :registerSensorDataListener)) { return; }
        var fs = 25;
        if (Sensor has :getMaxSampleRate) {
            fs = Sensor.getMaxSampleRate();
            if (fs > 50) { fs = 50; }
            if (fs < 10) { return; }  // too slow to see 2 Hz compressions
        }
        try {
            _detector = new CompressionDetector(fs);
            Sensor.registerSensorDataListener(method(:onSensorData), {
                :period => 1,
                :accelerometer => {
                    :enabled => true,
                    :sampleRate => fs
                }
            });
            sensorOk = true;
        } catch (e) {
            System.println("Accelerometer unavailable: " + e.getErrorMessage());
            _detector = null;
        }
    }

    private function stopSensor() as Void {
        if (sensorOk && Sensor has :unregisterSensorDataListener) {
            try { Sensor.unregisterSensorDataListener(); } catch (e) { }
        }
    }

    function onSensorData(data as Sensor.SensorData) as Void {
        if (!running || _detector == null) { return; }
        var accel = data.accelerometerData;
        if (accel == null || accel.x == null || accel.y == null || accel.z == null) { return; }
        var events = (_detector as CompressionDetector).addSamples(accel.x, accel.y, accel.z);
        for (var i = 0; i < events.size(); i++) {
            var ev = events[i] as Array;
            onCompression(ev[0] as Float, ev[1] as Float, ev[2] as Number);
        }
        if (events.size() > 0) {
            _lastCompressionWallMs = System.getTimer();
            WatchUi.requestUpdate();
        }
    }

    private function onCompression(tMs as Float, rawDepth as Float, r as Number) as Void {
        count++;
        var block = _blocks[_blocks.size() - 1] as Array;
        block[0] = (block[0] as Number) + 1;

        if (_lastCompT >= 0) {
            var gap = tMs - _lastCompT;
            if (gap <= ON_CHEST_GAP_MS) { _onChestMs += gap; }
        }
        _lastCompT = tMs;

        if (r > 0 && rawDepth >= 0) {
            // r/rawDepth are only valid when this compression closed a cycle
            rate = r;
            _rateN++;
            _rateSum += r;
            if (r >= RATE_LOW && r <= RATE_HIGH) { _rateGood++; }
            block[1] = (block[1] as Number) + r;
            block[2] = (block[2] as Number) + 1;
        }
        if (rawDepth >= 0) {
            var d = rawDepth * _depthCal;
            depthCm = d;
            _depthN++;
            _depthSum += d;
            if (d < DEPTH_LOW) {
                _depthShallow++;
            } else if (d > DEPTH_HIGH) {
                _depthDeep++;
            } else {
                _depthGood++;
            }
            block[3] = (block[3] as Float) + d;
            block[4] = (block[4] as Number) + 1;
        }
    }

    // --- live coaching -------------------------------------------------------
    //! 0 = no data, 1 = too slow, 2 = good, 3 = too fast
    function rateStatus() as Number {
        if (rate <= 0 || pausedMs() > 0) { return 0; }
        if (rate < RATE_LOW) { return 1; }
        if (rate > RATE_HIGH) { return 3; }
        return 2;
    }

    //! 0 = no data, 1 = too shallow, 2 = good, 3 = too deep
    function depthStatus() as Number {
        if (depthCm < 0 || pausedMs() > 0) { return 0; }
        if (depthCm < DEPTH_LOW) { return 1; }
        if (depthCm > DEPTH_HIGH) { return 3; }
        return 2;
    }

    // --- report ----------------------------------------------------------------
    private function pct(n as Number, d as Number) as Number {
        if (d <= 0) { return -1; }
        return (n * 100.0 / d + 0.5).toNumber();
    }

    private function buildReport() as Dictionary {
        var total = _endMs - _startMs;
        // each run of compressions also owns ~one cycle of its own duration
        var avgInterval = _rateN > 0 ? 60000.0 / (_rateSum.toFloat() / _rateN) : 0.0;
        var onChest = _onChestMs + (count > 0 ? avgInterval : 0.0);
        if (onChest > total) { onChest = total.toFloat(); }

        var blocks = [];
        for (var i = 0; i < _blocks.size(); i++) {
            var b = _blocks[i] as Array;
            var bRate = (b[2] as Number) > 0 ? ((b[1] as Number).toFloat() / (b[2] as Number) + 0.5).toNumber() : -1;
            var bDepth = (b[4] as Number) > 0 ? (b[3] as Float) / (b[4] as Number) : -1.0;
            blocks.add([b[0], bRate, bDepth]);
        }

        var startSec = _startMoment != null ? (_startMoment as Time.Moment).value() : 0;
        return {
            "start" => startSec,
            "dur" => total,
            "n" => count,
            "bpm" => bpm,
            "sensor" => sensorOk,
            "rate" => _rateN > 0 ? (_rateSum.toFloat() / _rateN + 0.5).toNumber() : -1,
            "rateOk" => pct(_rateGood, _rateN),
            "depth" => _depthN > 0 ? _depthSum / _depthN : -1.0,
            "depthOk" => pct(_depthGood, _depthN),
            "shallow" => pct(_depthShallow, _depthN),
            "deep" => pct(_depthDeep, _depthN),
            "ccf" => sensorOk && total > 0 ? pct(onChest.toNumber(), total) : -1,
            "handsOff" => sensorOk ? total - onChest.toNumber() : -1,
            "alerts" => cycle - 1,
            "blocks" => blocks
        };
    }
}
