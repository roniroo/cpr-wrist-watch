import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! Live CPR screen.
//!
//!   outer ring   fills over each 2-minute cycle
//!   top          stopwatch since START
//!   middle       measured rate (/min) and depth, green = in target
//!   coaching     FASTER / SLOWER / PUSH HARDER / EASE UP / GOOD / HANDS OFF
//!   bottom       metronome beat dot, compression count, metronome bpm
class CprView extends WatchUi.View {

    private var _s as CprSession;
    var hintUntilMs as Number = 0;

    function initialize(session as CprSession) {
        View.initialize();
        _s = session;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        if (_s.alertActive()) {
            drawAlert(dc);
            return;
        }
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = h / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        // --- 2 minute progress ring ---
        var left = _s.msToNextAlert();
        var frac = 1.0 - left / 120000.0;
        var r = (w < h ? w : h) / 2 - 4;
        dc.setPenWidth(6);
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        if (frac > 0.003) {
            var deg = (360.0 * frac).toNumber();
            var end = 90 - deg;
            if (end < 0) { end += 360; }
            dc.setColor(left <= 10000 ? Graphics.COLOR_YELLOW : Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 90, end);
        }

        // --- stopwatch ---
        Fmt.centerText(dc, (h * 0.17).toNumber(), Graphics.FONT_NUMBER_MILD, Fmt.duration(_s.elapsedMs()), Graphics.COLOR_WHITE);
        Fmt.centerText(dc, (h * 0.29).toNumber(), Graphics.FONT_XTINY,
            "Cycle " + _s.cycle + "   swap in " + Fmt.duration(left + 999), Graphics.COLOR_LT_GRAY);

        // --- rate & depth ---
        var rateTxt = "--";
        var depthTxt = "--";
        if (_s.sensorOk && _s.rate > 0) { rateTxt = _s.rate.toString(); }
        if (_s.sensorOk && _s.depthCm >= 0) { depthTxt = Settings.formatDepth(_s.depthCm); }
        drawValue(dc, (w * 0.30).toNumber(), (h * 0.45).toNumber(), rateTxt, "/min", Fmt.statusColor(_s.rateStatus()));
        drawValue(dc, (w * 0.70).toNumber(), (h * 0.45).toNumber(), depthTxt, Settings.depthUnit(), Fmt.statusColor(_s.depthStatus()));

        // --- coaching ---
        var msg = coaching();
        Fmt.centerText(dc, (h * 0.68).toNumber(), Graphics.FONT_SMALL, msg[0] as String, msg[1] as Number);

        // --- beat dot ---
        var dotR = (h * 0.045).toNumber();
        var dotY = (h * 0.80).toNumber();
        if (_s.beatOn) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, dotY, dotR);
        } else {
            dc.setColor(Graphics.COLOR_DK_RED, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(2);
            dc.drawCircle(cx, dotY, dotR - 2);
        }

        // --- footer ---
        if (System.getTimer() < hintUntilMs) {
            Fmt.centerText(dc, (h * 0.90).toNumber(), Graphics.FONT_XTINY, "Press START to stop", Graphics.COLOR_YELLOW);
        } else {
            var footer = _s.sensorOk ? _s.count + " comp   " + _s.bpm + " bpm" : _s.bpm + " bpm";
            Fmt.centerText(dc, (h * 0.90).toNumber(), Graphics.FONT_XTINY, footer, Graphics.COLOR_LT_GRAY);
        }
    }

    private function drawValue(dc as Graphics.Dc, x as Number, y as Number, value as String, unit as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_LARGE, value, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y + dc.getFontHeight(Graphics.FONT_LARGE) / 2 + 2, Graphics.FONT_XTINY, unit,
            Graphics.TEXT_JUSTIFY_CENTER);
    }

    //! [text, colour]
    private function coaching() as Array {
        if (!_s.sensorOk) {
            return ["FOLLOW THE BEAT", Graphics.COLOR_WHITE];
        }
        var paused = _s.pausedMs();
        if (_s.count == 0) {
            return ["START PUSHING", Graphics.COLOR_WHITE];
        }
        if (paused > 0) {
            var sec = paused / 1000;
            if (sec >= 10) {
                return ["RESUME CPR " + sec + "s", Graphics.COLOR_RED];
            }
            return ["HANDS OFF " + sec + "s", Graphics.COLOR_ORANGE];
        }
        var rs = _s.rateStatus();
        if (rs == 1) { return ["FASTER", Graphics.COLOR_ORANGE]; }
        if (rs == 3) { return ["SLOWER", Graphics.COLOR_ORANGE]; }
        var ds = _s.depthStatus();
        if (ds == 1) { return ["PUSH HARDER", Graphics.COLOR_ORANGE]; }
        if (ds == 3) { return ["EASE UP", Graphics.COLOR_ORANGE]; }
        if (rs == 2 || ds == 2) { return ["GOOD", Graphics.COLOR_GREEN]; }
        return ["", Graphics.COLOR_WHITE];
    }

    private function drawAlert(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_RED);
        dc.clear();
        Fmt.centerText(dc, (h * 0.22).toNumber(), Graphics.FONT_NUMBER_MILD, Fmt.duration(_s.elapsedMs()), Graphics.COLOR_WHITE);
        Fmt.centerText(dc, (h * 0.42).toNumber(), Graphics.FONT_LARGE, "2 MINUTES", Graphics.COLOR_WHITE);
        Fmt.centerText(dc, (h * 0.60).toNumber(), Graphics.FONT_SMALL, "Switch compressor", Graphics.COLOR_WHITE);
        Fmt.centerText(dc, (h * 0.72).toNumber(), Graphics.FONT_SMALL, "Check rhythm", Graphics.COLOR_WHITE);
        Fmt.centerText(dc, (h * 0.86).toNumber(), Graphics.FONT_XTINY, "Cycle " + _s.cycle + " starting", Graphics.COLOR_WHITE);
    }
}

//! During CPR only the physical START key does anything. Touches, swipes and
//! other keys are swallowed so a wrist pressing on a chest can't stop or exit
//! the app, and BACK just reminds you how to stop.
class CprDelegate extends WatchUi.InputDelegate {

    private var _s as CprSession;
    private var _view as CprView?;

    function initialize(session as CprSession) {
        InputDelegate.initialize();
        _s = session;
    }

    function setView(view as CprView) as Void {
        _view = view;
    }

    function onKey(evt as WatchUi.KeyEvent) as Boolean {
        var key = evt.getKey();
        if (key == WatchUi.KEY_ENTER) {
            var report = _s.stop();
            var rv = new ReportView(report);
            WatchUi.switchToView(rv, new ReportDelegate(rv), WatchUi.SLIDE_UP);
            return true;
        }
        if (key == WatchUi.KEY_ESC && _view != null) {
            (_view as CprView).hintUntilMs = System.getTimer() + 2500;
            WatchUi.requestUpdate();
        }
        return true;
    }

    function onTap(evt as WatchUi.ClickEvent) as Boolean { return true; }
    function onSwipe(evt as WatchUi.SwipeEvent) as Boolean { return true; }
    function onHold(evt as WatchUi.ClickEvent) as Boolean { return true; }
    function onRelease(evt as WatchUi.ClickEvent) as Boolean { return true; }
    function onFlick(evt) as Boolean { return true; }
    function onDrag(evt) as Boolean { return true; }
}
