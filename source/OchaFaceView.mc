import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Activity;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Timer;
import Toybox.WatchUi;

class OchaFaceView extends WatchUi.WatchFace {
    // 390x390 前提のレイアウト。左におちゃ、右に日付・時刻パネル
    private const AVATAR_X = 26;
    private const PANEL_X = 218;
    private const PANEL_W = 156;
    // 新しいセリフを吹き出しで出し続ける秒数
    private const BUBBLE_SECONDS = 3 * 60;
    // 前回のセリフの折り返し幅（丸画面の右下に掛からない幅）
    private const LAST_LINE_W = 128;
    // 最後の取得成功からこの秒数を過ぎたら経過時間を出す（取得は 5 分間隔なので 3 回分）
    private const FETCH_STALE_SECONDS = 15 * 60;
    // セリフ表示中のアニメーション: 6fps・48 枚（8 秒ループ）
    private const FRAME_MS = 1000 / 6;
    private const FRAME_COUNT = 48;
    // 禁則処理の対象文字
    private const NO_START = "、。，．,.:;!?）)］]｝}」』】〉》〕！？：；ー～〜…‥・ゝゞヽヾ々ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ";
    private const NO_END = "（(［[｛{「『【〈《〔";

    private var _ocha as WatchUi.BitmapResource?;
    private var _frames as Array<ResourceId>;
    private var _frameBmp as WatchUi.BitmapResource?;
    private var _frameIndex as Number = -1;
    private var _animTimer as Timer.Timer?;
    private var _fontKey as String? = null;
    private var _fontVal as Graphics.FontType = Graphics.FONT_XTINY;
    private var _bubbleFont as WatchUi.FontResource?;
    private var _bubbleFontEn as WatchUi.FontResource?;
    private var _wrapKey as String? = null;
    private var _wrapLines as Array<String>? = null;
    private var _awake as Boolean = true;
    private var _burnIn as Boolean = false;

    function initialize() {
        WatchFace.initialize();
        var settings = System.getDeviceSettings();
        _burnIn = (settings has :requiresBurnInProtection) && settings.requiresBurnInProtection;
        _frames = [
            Rez.Drawables.W00, Rez.Drawables.W01, Rez.Drawables.W02, Rez.Drawables.W03, Rez.Drawables.W04, Rez.Drawables.W05,
            Rez.Drawables.W06, Rez.Drawables.W07, Rez.Drawables.W08, Rez.Drawables.W09, Rez.Drawables.W10, Rez.Drawables.W11,
            Rez.Drawables.W12, Rez.Drawables.W13, Rez.Drawables.W14, Rez.Drawables.W15, Rez.Drawables.W16, Rez.Drawables.W17,
            Rez.Drawables.W18, Rez.Drawables.W19, Rez.Drawables.W20, Rez.Drawables.W21, Rez.Drawables.W22, Rez.Drawables.W23,
            Rez.Drawables.W24, Rez.Drawables.W25, Rez.Drawables.W26, Rez.Drawables.W27, Rez.Drawables.W28, Rez.Drawables.W29,
            Rez.Drawables.W30, Rez.Drawables.W31, Rez.Drawables.W32, Rez.Drawables.W33, Rez.Drawables.W34, Rez.Drawables.W35,
            Rez.Drawables.W36, Rez.Drawables.W37, Rez.Drawables.W38, Rez.Drawables.W39, Rez.Drawables.W40, Rez.Drawables.W41,
            Rez.Drawables.W42, Rez.Drawables.W43, Rez.Drawables.W44, Rez.Drawables.W45, Rez.Drawables.W46, Rez.Drawables.W47
        ] as Array<ResourceId>;
    }

    function onLayout(dc as Dc) as Void {
    }

    function onShow() as Void {
        _ocha = WatchUi.loadResource(Rez.Drawables.Ocha) as WatchUi.BitmapResource;
        _bubbleFont = WatchUi.loadResource(Rez.Fonts.BubbleJp) as WatchUi.FontResource;
        _bubbleFontEn = WatchUi.loadResource(Rez.Fonts.BubbleEn) as WatchUi.FontResource;
    }

    function onHide() as Void {
        _ocha = null;
        stopAnimation();
        _frameBmp = null;
        _frameIndex = -1;
        _bubbleFont = null;
        _bubbleFontEn = null;
        _fontKey = null;
        _fontVal = Graphics.FONT_XTINY;
    }

    function onExitSleep() as Void {
        _awake = true;
        WatchUi.requestUpdate();
    }

    function onEnterSleep() as Void {
        _awake = false;
        stopAnimation(); // 低電力モードではタイマーが使えない
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        if (!_awake && _burnIn) {
            drawAlwaysOn(dc);
            return;
        }

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;

        // 上部: 心拍・歩数
        drawTopStats(dc, cx, 34);

        var line = activeLine();

        // 左: おちゃ（セリフ表示中は working のアニメーション。起きている間だけ動かす）
        var bmp = _ocha;
        if (line != null) {
            if (_awake) {
                startAnimation();
            }
            bmp = workingFrame(_animTimer != null ? (System.getTimer() / FRAME_MS) % FRAME_COUNT : 0);
        } else {
            stopAnimation();
            _frameBmp = null;
            _frameIndex = -1;
        }
        if (bmp != null) {
            dc.drawBitmap(AVATAR_X, h / 2 - bmp.getHeight() / 2, bmp);
        }

        // 右: 新しいセリフがあれば吹き出し、なければ日付・時刻（＋前回のセリフ）
        if (line != null) {
            drawBubble(dc, PANEL_X, h / 2, PANEL_W, line);
        } else {
            drawClockPanel(dc, PANEL_X, h / 2, PANEL_W);
        }

        // 下部: バッテリー・通知
        drawBottomStats(dc, cx, 322);
    }

    // working の i 枚目。前のフレームは参照を外してグラフィックスプールから解放させる
    private function workingFrame(i as Number) as WatchUi.BitmapResource? {
        if (i != _frameIndex || _frameBmp == null) {
            _frameBmp = null;
            _frameBmp = WatchUi.loadResource(_frames[i]) as WatchUi.BitmapResource;
            _frameIndex = i;
        }
        return _frameBmp;
    }

    // ウォッチフェイスのタイマーは高電力モード（onExitSleep〜onEnterSleep）の間だけ使える
    private function startAnimation() as Void {
        if (_animTimer == null) {
            var t = new Timer.Timer();
            t.start(method(:onFrame), FRAME_MS, true);
            _animTimer = t;
        }
    }

    private function stopAnimation() as Void {
        var t = _animTimer;
        if (t != null) {
            t.stop();
            _animTimer = null;
        }
    }

    function onFrame() as Void {
        WatchUi.requestUpdate();
    }

    // 表示中のセリフ。届いてから BUBBLE_SECONDS 以内なら返す
    private function activeLine() as String? {
        var text = Application.Storage.getValue("lineText");
        var at = Application.Storage.getValue("lineAt");
        if (text instanceof String && at instanceof Number && Time.now().value() - at < BUBBLE_SECONDS) {
            return text;
        }
        return null;
    }

    // 右パネルに吹き出し（しっぽは左のおちゃ向き）と小さい時刻
    private function drawBubble(dc as Dc, x as Number, cy as Number, width as Number, text as String) as Void {
        // 丸画面の角に掛からないよう、パネルより少し内側に描く
        x += 2;
        width -= 10;
        var top = cy - 95;
        var h = 162;
        var r = 16;

        dc.setColor(0xF2EAD3, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, top, width, h, r);
        dc.fillPolygon([[x + 1, cy - 30], [x + 1, cy - 8], [x - 14, cy - 22]]);

        var font = bubbleFontFor(dc, text);
        var lh = dc.getFontHeight(font);
        var pad = 10;
        var lines = wrapText(dc, text, font, width - pad * 2, (h - pad * 2) / lh);
        var ty = top + (h - lines.size() * lh) / 2;
        dc.setColor(0x222222, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < lines.size(); i++) {
            dc.drawText(x + pad, ty + i * lh, font, lines[i], Graphics.TEXT_JUSTIFY_LEFT);
        }

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + width / 2, top + h + 4, Graphics.FONT_TINY, timeString(System.getClockTime()),
            Graphics.TEXT_JUSTIFY_CENTER);
    }

    // 英数字だけなら Roboto、同梱の日本語フォントに全文字あれば Kosugi、
    // それ以外（第2水準漢字・絵文字など）はシステムフォントに戻す
    private function bubbleFontFor(dc as Dc, text as String) as Graphics.FontType {
        // 1 文字ずつ幅を測るので結果をキャッシュする（アニメーション中は毎フレーム呼ばれるため）
        if (text.equals(_fontKey)) {
            return _fontVal;
        }
        var f = pickBubbleFont(dc, text);
        _fontKey = text;
        _fontVal = f;
        return f;
    }

    private function pickBubbleFont(dc as Dc, text as String) as Graphics.FontType {
        var chars = text.toCharArray();
        var en = _bubbleFontEn;
        if (en != null && isAscii(chars)) {
            return en;
        }
        var jp = _bubbleFont;
        if (jp == null) {
            return Graphics.FONT_XTINY;
        }
        for (var i = 0; i < chars.size(); i++) {
            var c = chars[i];
            if (c != ' ' && c != '\n' && dc.getTextWidthInPixels(c.toString(), jp) == 0) {
                return Graphics.FONT_XTINY;
            }
        }
        return jp;
    }

    private function isAscii(chars as Array<Char>) as Boolean {
        for (var i = 0; i < chars.size(); i++) {
            var n = chars[i].toNumber();
            if ((n < 0x20 || n > 0x7E) && n != 0x0A && n != 0x2026) {
                return false;
            }
        }
        return true;
    }

    private function lastSpace(str as String) as Number {
        var chars = str.toCharArray();
        for (var i = chars.size() - 1; i >= 0; i--) {
            if (chars[i] == ' ') {
                return i;
            }
        }
        return -1;
    }

    // 1 文字ずつ幅を測って折り返す（日本語は空白で区切れないため）。英単語は空白位置で折り返す。
    // 禁則: 行頭に来てはいけない文字（NO_START）が行頭に来るなら、前の行の末尾を一緒に次の行へ送る（追い出し。
    // ぶら下げは吹き出しの枠からはみ出すため使わない）。
    // 行末に来てはいけない文字（NO_END）は次の行へ送る。日本語の最終行が 1 文字だけなら前の行から 1 文字送る。
    // 行数超過は末尾を「…」。同じ引数の結果はキャッシュする（アニメーション中は毎フレーム呼ばれるため）
    private function wrapText(dc as Dc, text as String, font as Graphics.FontType, maxW as Number, maxLines as Number) as Array<String> {
        var key = text + "|" + maxW + "|" + maxLines + "|" + (font == _bubbleFontEn ? "en" : "jp");
        if (key.equals(_wrapKey) && _wrapLines != null) {
            return _wrapLines as Array<String>;
        }
        var lines = [] as Array<String>;
        var chars = text.toCharArray();
        var line = "";
        var lastWrapped = false;
        for (var i = 0; i < chars.size(); i++) {
            var c = chars[i];
            if (c == '\n') {
                lines.add(line);
                line = "";
                lastWrapped = false;
                continue;
            }
            var next = line + c;
            if (line.length() == 0 || dc.getTextWidthInPixels(next, font) <= maxW) {
                line = next;
                continue;
            }
            if (c == ' ') {
                lines.add(line);
                line = "";
                lastWrapped = true;
                continue;
            }
            var sp = lastSpace(line);
            var carry = "";
            if (sp > 0 && c.toNumber() <= 0x7E) {
                // 英単語の途中なら直前の空白で折り返す
                carry = line.substring(sp + 1, line.length()) as String;
                line = line.substring(0, sp) as String;
            } else {
                var lc = line.toCharArray();
                var k = 0;
                if (isNoStart(c)) {
                    // 追い出し: 送る文字自体も行頭禁則なら、さらに 1 文字ずつ遡る
                    k = 1;
                    while (k < lc.size() - 1 && isNoStart(lc[lc.size() - k])) {
                        k++;
                    }
                }
                // 送った結果の行末が開き括弧なら、それも次の行へ
                if (lc.size() - k > 1 && isNoEnd(lc[lc.size() - k - 1])) {
                    k++;
                }
                if (k > 0 && k < lc.size()) {
                    carry = line.substring(lc.size() - k, lc.size()) as String;
                    line = line.substring(0, lc.size() - k) as String;
                }
            }
            lines.add(line);
            line = carry + c;
            lastWrapped = true;
        }
        if (line.length() > 0) {
            lines.add(line);
        }
        var n = lines.size();
        if (n > maxLines) {
            lines = lines.slice(0, maxLines);
            var last = lines[maxLines - 1];
            lines[maxLines - 1] = last.substring(0, last.length() - 1) + "…";
        } else if (n >= 2 && lastWrapped && lines[n - 1].length() == 1) {
            // 最終行が 1 文字だけ（日本語）なら前の行の末尾を送る。送った先頭が行頭禁則文字なら 2 文字送る
            var prev = lines[n - 2];
            var pc = prev.toCharArray();
            var k = isNoStart(pc[pc.size() - 1]) ? 2 : 1;
            if (pc.size() - k >= 2 && pc[pc.size() - k].toNumber() > 0x7F && pc[pc.size() - k - 1] != ' ') {
                lines[n - 2] = prev.substring(0, pc.size() - k) as String;
                lines[n - 1] = (prev.substring(pc.size() - k, pc.size()) as String) + lines[n - 1];
            }
        }
        _wrapKey = key;
        _wrapLines = lines;
        return lines;
    }

    private function isNoStart(c as Char) as Boolean {
        return NO_START.find(c.toString()) != null;
    }

    private function isNoEnd(c as Char) as Boolean {
        return NO_END.find(c.toString()) != null;
    }

    // 右パネル。x は左端、cy は縦中心
    private function drawClockPanel(dc as Dc, x as Number, cy as Number, width as Number) as Void {
        var clock = System.getClockTime();
        var now = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
        var mx = x + width / 2;
        var time = timeString(clock);

        var candidates = [Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE];
        var timeFont = candidates[candidates.size() - 1];
        for (var i = 0; i < candidates.size(); i++) {
            if (dc.getTextWidthInPixels(time, candidates[i]) <= width) {
                timeFont = candidates[i];
                break;
            }
        }

        var dateFont = Graphics.FONT_TINY;
        var dateStr = Lang.format("$1$/$2$ $3$", [monthNumber(), now.day, now.day_of_week]);
        var dh = dc.getFontHeight(dateFont);
        var th = dc.getFontHeight(timeFont);
        var top = cy - (dh + th) / 2;

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(mx, top, dateFont, dateStr, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(mx, top + dh, timeFont, time, Graphics.TEXT_JUSTIFY_CENTER);

        // 前回のセリフを時刻の下に小さく（日付・時刻の位置とサイズは変えない）
        var last = Application.Storage.getValue("lineText");
        if (last instanceof String) {
            var font = bubbleFontFor(dc, last);
            if (font == Graphics.FONT_XTINY) {
                return; // 同梱フォントで出せない文字を含むときは出さない（XTINY だと大きすぎる）
            }
            var lines = wrapText(dc, last, font, LAST_LINE_W, 2);
            var lh = dc.getFontHeight(font);
            var y = top + dh + th + 2;
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            for (var i = 0; i < lines.size(); i++) {
                dc.drawText(mx, y + i * lh, font, lines[i], Graphics.TEXT_JUSTIFY_CENTER);
            }
        }
    }

    private function drawTopStats(dc as Dc, cx as Number, y as Number) as Void {
        var font = Graphics.FONT_XTINY;
        var iconY = y + dc.getFontHeight(font) / 2;
        var iconW = 24;
        var gap = 22;
        var hr = currentHeartRate();
        var steps = ActivityMonitor.getInfo().steps;
        var hrText = hr == null ? "--" : hr.toString();
        var stepText = steps == null ? "--" : steps.toString();

        var total = iconW * 2 + gap + dc.getTextWidthInPixels(hrText, font) + dc.getTextWidthInPixels(stepText, font);
        var x = cx - total / 2;
        drawHeart(dc, x + 9, iconY);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + iconW, y, font, hrText, Graphics.TEXT_JUSTIFY_LEFT);
        x += iconW + dc.getTextWidthInPixels(hrText, font) + gap;
        drawShoe(dc, x + 9, iconY);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + iconW, y, font, stepText, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // バッテリー + 通知件数（1件以上）または電話未接続表示 + セリフ取得の異常表示
    private function drawBottomStats(dc as Dc, cx as Number, y as Number) as Void {
        var font = Graphics.FONT_XTINY;
        var iconY = y + dc.getFontHeight(font) / 2;
        var iconW = 28;
        var gap = 22;
        var settings = System.getDeviceSettings();
        var batt = System.getSystemStats().battery;
        var battText = batt.format("%d") + "%";
        var count = settings.notificationCount;

        var extraText = null;
        if (!settings.phoneConnected) {
            extraText = "phone off";
        } else if (count > 0) {
            extraText = count.toString();
        }
        // 電話未接続中は取得できないのが当然なので出さない（phone off で分かる）
        var fetch = settings.phoneConnected ? fetchStatus() : null;

        var total = iconW + dc.getTextWidthInPixels(battText, font);
        if (extraText != null) {
            total += gap + dc.getTextWidthInPixels(extraText, font) + (settings.phoneConnected ? iconW : 0);
        }
        if (fetch != null) {
            total += gap + iconW + dc.getTextWidthInPixels(fetch[0] as String, font);
        }
        var x = cx - total / 2;
        drawBattery(dc, x, iconY, batt);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + iconW, y, font, battText, Graphics.TEXT_JUSTIFY_LEFT);
        x += iconW + dc.getTextWidthInPixels(battText, font) + gap;

        if (extraText != null) {
            if (settings.phoneConnected) {
                drawEnvelope(dc, x + 9, iconY);
                x += iconW;
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            } else {
                dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            }
            dc.drawText(x, y, font, extraText, Graphics.TEXT_JUSTIFY_LEFT);
            x += dc.getTextWidthInPixels(extraText, font) + gap;
        }

        if (fetch != null) {
            var color = fetch[1] as Number;
            drawBubbleIcon(dc, x + 9, iconY, color);
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + iconW, y, font, fetch[0] as String, Graphics.TEXT_JUSTIFY_LEFT);
        }
    }

    // セリフ取得の状態。正常なら null。
    // 直近の取得が失敗 → [応答コード, 赤]。成功しているが最後の成功から FETCH_STALE_SECONDS 以上 → [経過時間, 灰]
    private function fetchStatus() as [String, Number]? {
        var code = Application.Storage.getValue("lastCode");
        if (!(code instanceof Number)) {
            return null; // まだ一度も取得していない
        }
        if (code != 200) {
            return [code.toString(), 0xFF3B30];
        }
        var okAt = Application.Storage.getValue("okAt");
        if (okAt instanceof Number) {
            var age = Time.now().value() - okAt;
            if (age >= FETCH_STALE_SECONDS) {
                var label = age < 3600 ? (age / 60) + "m" : (age < 86400 ? (age / 3600) + "h" : (age / 86400) + "d");
                return [label, Graphics.COLOR_LT_GRAY];
            }
        }
        return null;
    }

    // AOD: 焼き付き対策として時刻だけを暗めに描き、毎分位置をずらす
    private function drawAlwaysOn(dc as Dc) as Void {
        var clock = System.getClockTime();
        var offsets = [[0, 0], [-12, 8], [10, -6], [-6, -10], [8, 10]];
        var o = offsets[clock.min % offsets.size()];
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2 + o[0], dc.getHeight() / 2 + o[1], Graphics.FONT_NUMBER_MILD,
            timeString(clock), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function timeString(clock as System.ClockTime) as String {
        var hour = clock.hour;
        if (!System.getDeviceSettings().is24Hour) {
            hour = hour % 12;
            if (hour == 0) { hour = 12; }
        }
        return Lang.format("$1$:$2$", [hour.format("%d"), clock.min.format("%02d")]);
    }

    private function monthNumber() as Number {
        return Gregorian.info(Time.now(), Time.FORMAT_SHORT).month as Number;
    }

    private function currentHeartRate() as Number? {
        var act = Activity.getActivityInfo();
        if (act != null && act.currentHeartRate != null) {
            return act.currentHeartRate;
        }
        var it = ActivityMonitor.getHeartRateHistory(1, true);
        var sample = it.next();
        if (sample != null && sample.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
            return sample.heartRate;
        }
        return null;
    }

    private function drawHeart(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(0xFF3B5C, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x - 4, y - 3, 5);
        dc.fillCircle(x + 4, y - 3, 5);
        dc.fillPolygon([[x - 9, y - 1], [x + 9, y - 1], [x, y + 8]]);
    }

    private function drawShoe(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(0x4CD964, Graphics.COLOR_TRANSPARENT);
        dc.fillEllipse(x - 3, y - 2, 4, 7);
        dc.fillEllipse(x + 5, y + 2, 4, 7);
    }

    private function drawBattery(dc as Dc, x as Number, y as Number, pct as Float) as Void {
        var color = pct > 30 ? 0x4CD964 : (pct > 15 ? 0xFFCC00 : 0xFF3B30);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawRectangle(x, y - 6, 20, 12);
        dc.fillRectangle(x + 20, y - 3, 2, 6);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var fill = (16 * pct / 100).toNumber();
        if (fill < 1) { fill = 1; }
        dc.fillRectangle(x + 2, y - 4, fill, 8);
    }

    // 吹き出しの形のアイコン（セリフ取得の状態表示用）
    private function drawBubbleIcon(dc as Dc, x as Number, y as Number, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(x - 9, y - 7, 18, 11, 3);
        dc.fillPolygon([[x - 5, y + 3], [x - 1, y + 3], [x - 6, y + 8]]);
    }

    private function drawEnvelope(dc as Dc, x as Number, y as Number) as Void {
        dc.setColor(0xFF8A00, Graphics.COLOR_TRANSPARENT);
        dc.drawRectangle(x - 9, y - 6, 18, 12);
        dc.drawLine(x - 9, y - 6, x, y + 1);
        dc.drawLine(x, y + 1, x + 9, y - 6);
    }
}
