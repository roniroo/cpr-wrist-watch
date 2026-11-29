import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! End-of-CPR report, paged with UP/DOWN (or swipes).
class ReportView extends WatchUi.View {

    private var _pages as Array = [];   // [title, [[label, value, colour], ...]]
    var page as Number = 0;

    function initialize(report as Dictionary) {
        View.initialize();
        buildPages(report);
    }

    function pageCount() as Number {
        return _pages.size();
    }

    private function val(r as Dictionary, key as String, dflt as Object) as Object {
        var v = r.get(key);
        return v == null ? dflt : v as Object;
    }

    private function okColor(pct as Number) as Number {
        if (pct < 0) { return Graphics.COLOR_WHITE; }
        if (pct >= 80) { return Graphics.COLOR_GREEN; }
        if (pct >= 50) { return Graphics.COLOR_YELLOW; }
        return Graphics.COLOR_ORANGE;
    }

    private function buildPages(r as Dictionary) as Void {
        var white = Graphics.COLOR_WHITE;
        var startTxt = "--";
        var startSec = val(r, "start", 0) as Number;
        if (startSec > 0) {
            var info = Gregorian.info(new Time.Moment(startSec), Time.FORMAT_SHORT);
            startTxt = info.hour.format("%02d") + ":" + (info.min as Number).format("%02d");
        }
        var sensor = val(r, "sensor", false) as Boolean;
        var alerts = val(r, "alerts", 0) as Number;

        var summary = [
            ["Started", startTxt, white],
            ["Duration", Fmt.duration(val(r, "dur", 0) as Number), white],
            ["2-min alerts", alerts.toString(), white]
        ];
        if (sensor) {
            summary.add(["Compressions", (val(r, "n", 0) as Number).toString(), white]);
        }
        _pages.add(["CPR REPORT", summary]);

        if (!sensor) {
            _pages.add(["NO SENSOR", [
                ["Metronome", (val(r, "bpm", 0) as Number) + "/min", white],
                ["Rate/depth", "n/a", white]
            ]]);
            return;
        }

        var rate = val(r, "rate", -1) as Number;
        var rateOk = val(r, "rateOk", -1) as Number;
        _pages.add(["RATE", [
            ["Average", rate < 0 ? "--" : rate + "/min", white],
            ["In 100-120", Fmt.pct(rateOk), okColor(rateOk)],
            ["Metronome", (val(r, "bpm", 0) as Number) + "/min", white]
        ]]);

        var depth = val(r, "depth", -1.0) as Float;
        var depthOk = val(r, "depthOk", -1) as Number;
        var target = Settings.useInches() ? "In 2-2.4in" : "In 5-6cm";
        _pages.add(["DEPTH (est.)", [
            ["Average", Settings.formatDepth(depth) + Settings.depthUnit(), white],
            [target, Fmt.pct(depthOk), okColor(depthOk)],
            ["Too shallow", Fmt.pct(val(r, "shallow", -1) as Number), white],
            ["Too deep", Fmt.pct(val(r, "deep", -1) as Number), white]
        ]]);

        var ccf = val(r, "ccf", -1) as Number;
        _pages.add(["HANDS ON", [
            ["On chest", Fmt.pct(ccf), ccf < 0 ? white : (ccf >= 80 ? Graphics.COLOR_GREEN : (ccf >= 60 ? Graphics.COLOR_YELLOW : Graphics.COLOR_ORANGE))],
            ["Hands-off", Fmt.duration(val(r, "handsOff", 0) as Number), white],
            ["Target", ">80%", Graphics.COLOR_LT_GRAY]
        ]]);

        // per 2-minute cycle, 3 per page
        var blocks = val(r, "blocks", []) as Array;
        var rows = [];
        for (var i = 0; i < blocks.size(); i++) {
            var b = blocks[i] as Array;
            var bRate = b[1] as Number;
            var bDepth = b[2] as Float;
            var txt = "C" + (i + 1) + "  " + (bRate < 0 ? "--" : bRate.toString()) + "/min  " +
                Settings.formatDepth(bDepth) + Settings.depthUnit();
            rows.add(["", txt, white]);
            if (rows.size() == 3 || i == blocks.size() - 1) {
                _pages.add(["EACH 2 MIN", rows]);
                rows = [];
            }
        }
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var p = _pages[page] as Array;
        Fmt.centerText(dc, (h * 0.18).toNumber(), Graphics.FONT_TINY, p[0] as String, Graphics.COLOR_RED);

        var rows = p[1] as Array;
        var y0 = h * 0.36;
        var step = h * 0.14;
        for (var i = 0; i < rows.size(); i++) {
            var row = rows[i] as Array;
            var y = (y0 + i * step).toNumber();
            if ((row[0] as String).length() == 0) {
                Fmt.centerText(dc, y, Graphics.FONT_TINY, row[1] as String, row[2] as Number);
                continue;
            }
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx - 4, y, Graphics.FONT_XTINY, row[0] as String,
                Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(row[2] as Number, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx + 4, y, Graphics.FONT_SMALL, row[1] as String,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        Fmt.centerText(dc, (h * 0.91).toNumber(), Graphics.FONT_XTINY,
            (page + 1) + "/" + _pages.size(), Graphics.COLOR_DK_GRAY);
    }
}

class ReportDelegate extends WatchUi.BehaviorDelegate {

    private var _view as ReportView;

    function initialize(view as ReportView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onNextPage() as Boolean {
        if (_view.page < _view.pageCount() - 1) {
            _view.page++;
            WatchUi.requestUpdate();
        }
        return true;
    }

    function onPreviousPage() as Boolean {
        if (_view.page > 0) {
            _view.page--;
            WatchUi.requestUpdate();
        }
        return true;
    }

    function onSelect() as Boolean {
        return onNextPage();
    }

    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}
