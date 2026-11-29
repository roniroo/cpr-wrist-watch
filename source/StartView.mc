import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

//! Ready screen: shows the metronome rate, START begins CPR.
class StartView extends WatchUi.View {

    function initialize() {
        View.initialize();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        // red ring as a big "go" target
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(4);
        var r = (dc.getWidth() < h ? dc.getWidth() : h) / 2 - 4;
        dc.drawCircle(dc.getWidth() / 2, h / 2, r);

        Fmt.centerText(dc, (h * 0.18).toNumber(), Graphics.FONT_SMALL, "CPR Helper", Graphics.COLOR_RED);
        Fmt.centerText(dc, (h * 0.36).toNumber(), Graphics.FONT_XTINY, "METRONOME", Graphics.COLOR_LT_GRAY);
        Fmt.centerText(dc, (h * 0.50).toNumber(), Graphics.FONT_NUMBER_MILD, Settings.bpm.toString(), Graphics.COLOR_WHITE);
        Fmt.centerText(dc, (h * 0.63).toNumber(), Graphics.FONT_XTINY, "per min (UP/DOWN)", Graphics.COLOR_LT_GRAY);
        Fmt.centerText(dc, (h * 0.76).toNumber(), Graphics.FONT_TINY, "Press START", Graphics.COLOR_GREEN);
        Fmt.centerText(dc, (h * 0.87).toNumber(), Graphics.FONT_XTINY, "MENU: settings", Graphics.COLOR_DK_GRAY);
    }
}

class StartDelegate extends WatchUi.BehaviorDelegate {

    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onSelect() as Boolean {
        var session = new CprSession();
        session.start();
        var view = new CprView(session);
        var delegate = new CprDelegate(session);
        delegate.setView(view);
        WatchUi.pushView(view, delegate, WatchUi.SLIDE_IMMEDIATE);
        return true;
    }

    function onPreviousPage() as Boolean {
        Settings.setBpm(Settings.bpm + 1);
        WatchUi.requestUpdate();
        return true;
    }

    function onNextPage() as Boolean {
        Settings.setBpm(Settings.bpm - 1);
        WatchUi.requestUpdate();
        return true;
    }

    function onMenu() as Boolean {
        SettingsMenu.open();
        return true;
    }
}
