import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.Time;

(:background)
class OchaServiceDelegate extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        // 初回の即時登録（Moment）を 5 分間隔の繰り返しに切り替える
        if (!(Background.getTemporalEventRegisteredTime() instanceof Time.Duration)) {
            Background.registerForTemporalEvent(new Time.Duration(5 * 60));
        }
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        if (BASIC_USER.length() > 0) {
            options[:headers] = {
                "Authorization" => "Basic " + StringUtil.encodeBase64(BASIC_USER + ":" + BASIC_PASS)
            };
        }
        Communications.makeWebRequest(LINE_URL, null, options, method(:onResponse));
    }

    function onResponse(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary) {
            var id = data["id"];
            var text = data["text"];
            Background.exit({
                "code" => code,
                "id" => id instanceof Number ? id : null,
                "text" => text instanceof String ? text : null
            });
        } else {
            Background.exit({"code" => code});
        }
    }
}
