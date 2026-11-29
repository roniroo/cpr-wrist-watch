import Toybox.Application;
import Toybox.Lang;
import Toybox.System;

//! User settings. Stored as app Properties so they can be changed both on the
//! watch (Settings menu) and from the Garmin Connect / Connect IQ phone app.
module Settings {

    const MIN_BPM = 80;
    const MAX_BPM = 140;
    const DEFAULT_BPM = 120;

    const UNITS_AUTO = 0;
    const UNITS_CM = 1;
    const UNITS_IN = 2;

    var bpm as Number = DEFAULT_BPM;
    var sound as Boolean = true;
    var vibrate as Boolean = true;
    var units as Number = UNITS_AUTO;
    var depthCal as Number = 100;     // percent, scales the depth estimate

    function load() as Void {
        bpm = clamp(readNumber("bpm", DEFAULT_BPM), MIN_BPM, MAX_BPM);
        sound = readBool("sound", true);
        vibrate = readBool("vibrate", true);
        units = clamp(readNumber("units", UNITS_AUTO), UNITS_AUTO, UNITS_IN);
        depthCal = clamp(readNumber("depthCal", 100), 50, 200);
    }

    function setBpm(value as Number) as Void {
        bpm = clamp(value, MIN_BPM, MAX_BPM);
        write("bpm", bpm);
    }

    function setSound(value as Boolean) as Void {
        sound = value;
        write("sound", value);
    }

    function setVibrate(value as Boolean) as Void {
        vibrate = value;
        write("vibrate", value);
    }

    function setUnits(value as Number) as Void {
        units = clamp(value, UNITS_AUTO, UNITS_IN);
        write("units", units);
    }

    function useInches() as Boolean {
        if (units == UNITS_IN) { return true; }
        if (units == UNITS_CM) { return false; }
        return System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
    }

    function unitsLabel() as String {
        if (units == UNITS_IN) { return "Inches"; }
        if (units == UNITS_CM) { return "Centimeters"; }
        return useInches() ? "Auto (in)" : "Auto (cm)";
    }

    //! Depth in the user's units, formatted e.g. "5.4" or "2.1".
    function formatDepth(cm as Float) as String {
        if (cm < 0) { return "--"; }
        var v = useInches() ? cm / 2.54 : cm;
        return v.format("%.1f");
    }

    function depthUnit() as String {
        return useInches() ? "in" : "cm";
    }

    function clamp(v as Number, lo as Number, hi as Number) as Number {
        if (v < lo) { return lo; }
        if (v > hi) { return hi; }
        return v;
    }

    function readNumber(key as String, dflt as Number) as Number {
        try {
            var v = Application.Properties.getValue(key);
            if (v instanceof Number) { return v; }
            if (v instanceof Float || v instanceof Double || v instanceof Long) { return v.toNumber(); }
        } catch (e) {
        }
        return dflt;
    }

    function readBool(key as String, dflt as Boolean) as Boolean {
        try {
            var v = Application.Properties.getValue(key);
            if (v instanceof Boolean) { return v; }
        } catch (e) {
        }
        return dflt;
    }

    function write(key as String, value as Application.Properties.ValueType) as Void {
        try {
            Application.Properties.setValue(key, value);
        } catch (e) {
        }
    }
}
