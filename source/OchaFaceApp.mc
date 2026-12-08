import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class OchaFaceApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        scheduleFetch();
        return [new OchaFaceView()];
    }

    function getServiceDelegate() as [System.ServiceDelegate] {
        return [new OchaServiceDelegate()];
    }

    // バックグラウンドから届いたセリフを保存する。id が変わったときだけ表示開始時刻を更新
    function onBackgroundData(data as Application.PersistableType) as Void {
        if (data instanceof Dictionary) {
            var text = data["text"];
            var rawId = data["id"];
            var id = rawId instanceof Number ? rawId.toString() : (rawId instanceof String ? rawId : "");
            if (text instanceof String && text.length() > 0 && !id.equals(Storage.getValue("lineId"))) {
                Storage.setValue("lineId", id);
                Storage.setValue("lineText", text);
                Storage.setValue("lineAt", Time.now().value());
            }
            var rawCode = data["code"];
            var code = rawCode instanceof Number ? rawCode : -1;
            Storage.setValue("lastCode", code);
            if (code == 200) {
                Storage.setValue("okAt", Time.now().value());
            }
        }
        WatchUi.requestUpdate();
    }

    // 初回は即時（過去時刻の Moment は即発火）、以後は 5 分間隔
    private function scheduleFetch() as Void {
        try {
            if (Background.getLastTemporalEventTime() == null) {
                Background.registerForTemporalEvent(Time.now());
            } else if (!(Background.getTemporalEventRegisteredTime() instanceof Time.Duration)) {
                Background.registerForTemporalEvent(new Time.Duration(5 * 60));
            }
        } catch (e instanceof Background.InvalidBackgroundTimeException) {
            Background.registerForTemporalEvent(new Time.Duration(5 * 60));
        }
    }
}
