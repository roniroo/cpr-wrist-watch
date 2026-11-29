import Toybox.Graphics;
import Toybox.Lang;

module Fmt {

    //! 83000 -> "1:23", 3723000 -> "1:02:03"
    function duration(ms as Number) as String {
        if (ms < 0) { ms = 0; }
        var total = ms / 1000;
        var h = total / 3600;
        var m = (total % 3600) / 60;
        var s = total % 60;
        if (h > 0) {
            return h.format("%d") + ":" + m.format("%02d") + ":" + s.format("%02d");
        }
        return m.format("%d") + ":" + s.format("%02d");
    }

    function pct(p as Number) as String {
        return p < 0 ? "--" : p.format("%d") + "%";
    }

    //! Status colour: 0 none, 1/3 out of range, 2 good
    function statusColor(status as Number) as Number {
        if (status == 2) { return Graphics.COLOR_GREEN; }
        if (status == 1 || status == 3) { return Graphics.COLOR_ORANGE; }
        return Graphics.COLOR_WHITE;
    }

    function centerText(dc as Graphics.Dc, y as Number, font as Graphics.FontType, text as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, y, font, text,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
