import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

module SettingsMenu {

    function open() as Void {
        var menu = new WatchUi.Menu2({:title => "Settings"});
        menu.addItem(new WatchUi.MenuItem("Metronome rate", Settings.bpm + " /min", :bpm, {}));
        menu.addItem(new WatchUi.ToggleMenuItem("Beep", {:enabled => "On", :disabled => "Off"},
            :sound, Settings.sound, {}));
        menu.addItem(new WatchUi.ToggleMenuItem("Vibrate", {:enabled => "On", :disabled => "Off"},
            :vibrate, Settings.vibrate, {}));
        menu.addItem(new WatchUi.MenuItem("Depth units", Settings.unitsLabel(), :units, {}));
        menu.addItem(new WatchUi.MenuItem("Last report", null, :report, {}));
        WatchUi.pushView(menu, new SettingsMenuDelegate(), WatchUi.SLIDE_UP);
    }
}

class SettingsMenuDelegate extends WatchUi.Menu2InputDelegate {

    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :bpm) {
            var view = new RatePickerView(item);
            WatchUi.pushView(view, new RatePickerDelegate(view), WatchUi.SLIDE_LEFT);
        } else if (id == :sound) {
            Settings.setSound((item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :vibrate) {
            Settings.setVibrate((item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :units) {
            Settings.setUnits((Settings.units + 1) % 3);
            item.setSubLabel(Settings.unitsLabel());
            WatchUi.requestUpdate();
        } else if (id == :report) {
            var report = null;
            try {
                report = Application.Storage.getValue("lastReport");
            } catch (e) {
            }
            if (report instanceof Dictionary) {
                var rv = new ReportView(report as Dictionary);
                WatchUi.pushView(rv, new ReportDelegate(rv), WatchUi.SLIDE_LEFT);
            } else {
                item.setSubLabel("None yet");
                WatchUi.requestUpdate();
            }
        }
    }
}

//! Big-number picker: UP/DOWN change by 1, START saves, BACK cancels.
class RatePickerView extends WatchUi.View {

    var value as Number;
    private var _item as WatchUi.MenuItem;

    function initialize(item as WatchUi.MenuItem) {
        View.initialize();
        _item = item;
        value = Settings.bpm;
    }

    function save() as Void {
        Settings.setBpm(value);
        _item.setSubLabel(Settings.bpm + " /min");
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        Fmt.centerText(dc, (h * 0.20).toNumber(), Graphics.FONT_TINY, "Metronome", Graphics.COLOR_RED);
        Fmt.centerText(dc, (h * 0.33).toNumber(), Graphics.FONT_SMALL, "+", Graphics.COLOR_LT_GRAY);
        Fmt.centerText(dc, (h * 0.50).toNumber(), Graphics.FONT_NUMBER_MEDIUM, value.toString(), Graphics.COLOR_WHITE);
        Fmt.centerText(dc, (h * 0.67).toNumber(), Graphics.FONT_SMALL, "-", Graphics.COLOR_LT_GRAY);
        var note = (value >= 100 && value <= 120) ? "within 100-120" : "outside 100-120";
        Fmt.centerText(dc, (h * 0.80).toNumber(), Graphics.FONT_XTINY, note,
            (value >= 100 && value <= 120) ? Graphics.COLOR_GREEN : Graphics.COLOR_ORANGE);
        Fmt.centerText(dc, (h * 0.89).toNumber(), Graphics.FONT_XTINY, "START to save", Graphics.COLOR_DK_GRAY);
    }
}

class RatePickerDelegate extends WatchUi.BehaviorDelegate {

    private var _view as RatePickerView;

    function initialize(view as RatePickerView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onPreviousPage() as Boolean {
        return change(1);
    }

    function onNextPage() as Boolean {
        return change(-1);
    }

    private function change(delta as Number) as Boolean {
        _view.value = Settings.clamp(_view.value + delta, Settings.MIN_BPM, Settings.MAX_BPM);
        WatchUi.requestUpdate();
        return true;
    }

    function onSelect() as Boolean {
        _view.save();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
