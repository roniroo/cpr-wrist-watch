import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class CprApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
        Settings.load();
    }

    function onStop(state as Dictionary?) as Void {
    }

    function getInitialView() {
        return [new StartView(), new StartDelegate()];
    }

    //! Settings were changed from the phone app
    function onSettingsChanged() as Void {
        Settings.load();
        WatchUi.requestUpdate();
    }
}
