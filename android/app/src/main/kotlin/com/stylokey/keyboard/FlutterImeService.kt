package com.stylokey.keyboard

import android.inputmethodservice.InputMethodService
import android.media.AudioManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.FrameLayout
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class FlutterImeService : InputMethodService() {

    private var flutterEngine: FlutterEngine? = null
    private var flutterView: FlutterView? = null
    private var channel: MethodChannel? = null
    private var keyboardContainer: FrameLayout? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    // ── Prevent IME from going full-screen ─────────────────────────────────
    override fun onEvaluateFullscreenMode(): Boolean = false

    /** 구버전이 Int로 저장한 값도 안전하게 읽는다 (마이그레이션 ClassCastException 방지) */
    private fun storedHeightDp(prefs: android.content.SharedPreferences): Int {
        return try {
            prefs.getLong("flutter.keyboardHeight", 350L).toInt()
        } catch (_: ClassCastException) {
            try { prefs.getInt("flutter.keyboardHeight", 350) } catch (_: Throwable) { 350 }
        } catch (_: Throwable) { 350 }
    }

    // ── InputConnection 직렬 실행 큐 ────────────────────────────────────────
    // currentInputConnection이 일시적으로 null이면 해당 편집만 지연되어 뒤따르는
    // 편집보다 나중에 적용될 수 있다(= 글자 순서가 뒤바뀜). 큐에 쌓아 두고
    // 순서를 보존한 채로 한꺼번에 흘려보낸다.
    private val pendingActions = ArrayDeque<(android.view.inputmethod.InputConnection) -> Unit>()
    private var flushScheduled = false

    private fun withInputConnection(action: (android.view.inputmethod.InputConnection) -> Unit) {
        val ic = currentInputConnection
        if (ic != null && pendingActions.isEmpty()) {
            action(ic)
            return
        }
        pendingActions.addLast(action)
        scheduleFlush(0)
    }

    private fun scheduleFlush(attempt: Int) {
        if (flushScheduled) return
        flushScheduled = true
        mainHandler.postDelayed({
            flushScheduled = false
            val ic = currentInputConnection
            if (ic == null) {
                if (attempt < 5) scheduleFlush(attempt + 1) else pendingActions.clear()
                return@postDelayed
            }
            ic.beginBatchEdit()
            while (pendingActions.isNotEmpty()) pendingActions.removeFirst()(ic)
            ic.endBatchEdit()
        }, 20)
    }

    // ── 자체 편집 추적 ──────────────────────────────────────────────────────
    // onUpdateSelection은 대상 앱이 비동기로 호출하므로, 빠르게 입력하면 이미
    // 지나간 상태를 뒤늦게 알려 온다. 그 값을 "사용자가 커서를 옮겼다"로 오해하면
    // 조합 중이던 음절이 제멋대로 확정되거나, 반대로 진짜 커서 이동을 삼켜버려
    // 글자가 엉뚱한 자리에 찍힌다.
    //
    // 과거에는 "진행 중 편집 수" 카운터 하나로 구분했는데, onUpdateSelection
    // 콜백은 편집 1건당 1회로 오지 않는다(여러 편집이 하나로 합쳐지거나, 늦게
    // 오거나, 아예 안 오기도 함). 카운터가 어긋나면 진짜 커서 이동을 자체 편집으로
    // 오인해 조합을 끝내지 않아, 다음 글자가 이전 조합 위치에 찍히는 치명적 버그가
    // 났다. 그래서 카운터 대신 "우리가 예측한 커서 위치"들을 큐로 쌓아 두고,
    // 도착한 콜백이 그 중 하나와 맞으면 자체 편집(그 지점까지 소비), 아무것과도
    // 안 맞으면 사용자가 직접 옮긴 것으로 처리한다.
    private var expectedSelStart = -1
    private var expectedSelEnd = -1
    private var composingLen = 0
    private val expectedQueue = ArrayDeque<IntArray>()  // 각 원소 = [selStart, selEnd]
    // 이미 소비됐거나 지나간 예측 위치들. 늦게/중복 도착한 콜백을 사용자
    // 커서 이동으로 오인해 조합을 끊지 않도록 최근 것들을 기억해 둔다.
    private val recentExpected = ArrayDeque<IntArray>()

    /** 편집 하나(또는 배치 하나)를 마친 뒤, 예측된 커서 위치를 큐에 등록 */
    private fun enqueueExpected() {
        if (expectedSelEnd < 0) return
        expectedQueue.addLast(intArrayOf(expectedSelStart, expectedSelEnd))
        recentExpected.addLast(intArrayOf(expectedSelStart, expectedSelEnd))
        // 폭주 방지: 예측이 과도하게 쌓이면 오래된 것부터 버린다.
        while (expectedQueue.size > 32) expectedQueue.removeFirst()
        while (recentExpected.size > 16) recentExpected.removeFirst()
    }

    /** composing 영역이 [text]로 확정 커밋됨 */
    private fun expectCommit(text: String) {
        val hadComposing = composingLen
        composingLen = 0  // 커서 예측이 시드되지 않았어도 조합 길이는 항상 추적
        if (expectedSelEnd < 0) return
        expectedSelEnd = expectedSelEnd - hadComposing + text.length
        expectedSelStart = expectedSelEnd
    }

    /** composing 영역이 [text]로 교체됨 (빈 문자열이면 조합 종료) */
    private fun expectCompose(text: String) {
        val hadComposing = composingLen
        composingLen = text.length  // 시드 여부와 무관하게 항상 추적
        if (text.isEmpty()) {
            // finishComposingText: 글자/커서는 그대로 두고 조합만 확정한다.
            // (이전 코드는 여기서 커서를 composingLen만큼 앞당겨 예측이 틀렸다.)
            return
        }
        if (expectedSelEnd < 0) return
        expectedSelEnd = expectedSelEnd - hadComposing + text.length
        expectedSelStart = expectedSelEnd
    }

    /** 커서 앞 [n]글자 삭제 */
    private fun expectDelete(n: Int) {
        // deleteSurroundingText는 composing 영역 밖(앞)의 글자를 지우므로
        // composingLen은 유지한다. (깎으면 이후 예측이 전부 어긋난다)
        if (expectedSelEnd < 0) return
        val d = minOf(n, expectedSelEnd)
        expectedSelEnd -= d
        expectedSelStart = expectedSelEnd
    }

    private var onDeviceProofreader: OnDeviceProofreader? = null
    private fun onDevice(): OnDeviceProofreader =
        onDeviceProofreader ?: OnDeviceProofreader(this).also { onDeviceProofreader = it }

    override fun onCreate() {
        super.onCreate()

        flutterEngine = FlutterEngine(this).also { engine ->
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                    "imeMain"
                )
            )
            engine.lifecycleChannel.appIsResumed()

            channel = MethodChannel(
                engine.dartExecutor.binaryMessenger,
                "com.example.keyboard12345/ime"
            ).apply {
                setMethodCallHandler { call, result ->
                    // 방어: 핸들러 내부 예외가 IME 프로세스 전체를 죽이지 않게 한다.
                    try {
                    when (call.method) {
                        "commitText" -> {
                            val text = call.argument<String>("text") ?: ""
                            expectCommit(text)
                            enqueueExpected()
                            withInputConnection { ic -> ic.commitText(text, 1) }
                            result.success(null)
                        }
                        "setComposingText" -> {
                            val text = call.argument<String>("text") ?: ""
                            expectCompose(text)
                            enqueueExpected()
                            withInputConnection { ic ->
                                if (text.isEmpty()) ic.finishComposingText()
                                else ic.setComposingText(text, 1)
                            }
                            result.success(null)
                        }
                        // 확정 커밋 + 다음 조합 설정을 한 번의 배치로 처리.
                        // 두 번의 개별 호출 사이에 앱이 중간 상태를 관찰해
                        // 조합이 끊기는 문제를 막는다.
                        "commitAndCompose" -> {
                            val commit = call.argument<String>("commit") ?: ""
                            val composing = call.argument<String>("composing") ?: ""
                            expectCommit(commit)
                            expectCompose(composing)
                            enqueueExpected()  // 배치 1회 = 예측 1건
                            withInputConnection { ic ->
                                ic.beginBatchEdit()
                                if (commit.isNotEmpty()) ic.commitText(commit, 1)
                                if (composing.isEmpty()) ic.finishComposingText()
                                else ic.setComposingText(composing, 1)
                                ic.endBatchEdit()
                            }
                            result.success(null)
                        }
                        // 더블탭 업그레이드용: 현재 composing 영역을 그대로 교체한다.
                        // finish -> delete -> compose의 3단계 처리는 빠른 연속 입력에서
                        // selection 콜백과 엇갈려 자모가 분리되는 원인이 된다.
                        "replaceComposing" -> {
                            val newText = call.argument<String>("text") ?: ""
                            expectCompose(newText)
                            enqueueExpected()
                            withInputConnection { ic ->
                                if (newText.isEmpty()) ic.finishComposingText()
                                else ic.setComposingText(newText, 1)
                            }
                            result.success(null)
                        }
                        // 자판 전환 시 composing을 원자적으로 commit + 종료
                        "switchModeCommit" -> {
                            val text = call.argument<String>("text") ?: ""
                            expectCommit(text)
                            enqueueExpected()
                            withInputConnection { ic ->
                                ic.beginBatchEdit()
                                if (text.isNotEmpty()) {
                                    ic.commitText(text, 1)
                                }
                                ic.finishComposingText()
                                ic.endBatchEdit()
                            }
                            result.success(null)
                        }
                        "deleteSurroundingText" -> {
                            expectDelete(1)
                            enqueueExpected()
                            withInputConnection { ic -> ic.deleteSurroundingText(1, 0) }
                            result.success(null)
                        }
                        "updateKeyboardHeight" -> {
                            val heightDp = call.argument<Int>("height") ?: 350
                            updateViewHeight(heightDp)
                            result.success(null)
                        }
                        "onDeviceProofreadStatus" -> {
                            onDevice().status { result.success(it) }
                        }
                        "onDeviceProofreadDownload" -> {
                            onDevice().download { ok, msg -> result.success(mapOf("ok" to ok, "msg" to msg)) }
                        }
                        "onDeviceProofread" -> {
                            val text = call.argument<String>("text") ?: ""
                            onDevice().correct(text) { ok, out -> result.success(mapOf("ok" to ok, "text" to out)) }
                        }
                        "getTextBeforeCursor" -> {
                            val length = call.argument<Int>("length") ?: 100
                            val ic = currentInputConnection
                            if (ic == null) {
                                result.success("")
                            } else {
                                val text = ic.getTextBeforeCursor(length, 0)
                                result.success(text?.toString() ?: "")
                            }
                        }
                        "replaceTextBeforeCursor" -> {
                            val oldLen = call.argument<Int>("oldLen") ?: 0
                            val newText = call.argument<String>("newText") ?: ""
                            expectDelete(oldLen)
                            expectCommit(newText)
                            enqueueExpected()  // 배치 1회 = 예측 1건
                            withInputConnection { ic ->
                                ic.beginBatchEdit()
                                ic.deleteSurroundingText(oldLen, 0)
                                ic.commitText(newText, 1)
                                ic.endBatchEdit()
                            }
                            result.success(null)
                        }
                        "performEditorAction" -> {
                            val opts = currentInputEditorInfo?.imeOptions
                                ?: EditorInfo.IME_ACTION_DONE
                            sendDefaultEditorAction(
                                (opts and EditorInfo.IME_MASK_ACTION) == EditorInfo.IME_ACTION_NONE
                            )
                            result.success(null)
                        }
                        "vibrate" -> {
                            // level: 0=약(15ms), 1=중(25ms), 2=강(45ms)
                            val level = call.argument<Int>("level") ?: 1
                            val (durationMs, amplitude) = when (level) {
                                0 -> Pair(12L, 60)
                                2 -> Pair(45L, VibrationEffect.DEFAULT_AMPLITUDE)
                                else -> Pair(25L, VibrationEffect.DEFAULT_AMPLITUDE)
                            }
                            @Suppress("DEPRECATION")
                            val vibrator = getSystemService(VIBRATOR_SERVICE) as? Vibrator
                            vibrator?.let {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    it.vibrate(VibrationEffect.createOneShot(durationMs, amplitude))
                                } else {
                                    @Suppress("DEPRECATION")
                                    it.vibrate(durationMs)
                                }
                            }
                            result.success(null)
                        }
                        "playKeySound" -> {
                            // volume: 0.0~1.0, theme: 0=기본, 1=타자기, 2=부드러움
                            val volume = (call.argument<Double>("volume") ?: 0.5).toFloat()
                            val theme = call.argument<Int>("theme") ?: 0
                            val soundEffect = when (theme) {
                                1 -> AudioManager.FX_KEYPRESS_RETURN   // 타자기
                                2 -> AudioManager.FX_KEYPRESS_SPACEBAR // 부드러움
                                else -> AudioManager.FX_KEYPRESS_STANDARD // 기본
                            }
                            val am = getSystemService(AUDIO_SERVICE) as? AudioManager
                            am?.playSoundEffect(soundEffect, volume)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                    } catch (t: Throwable) {
                        android.util.Log.e("StyloKey", "IME channel error: ${call.method}", t)
                        try { result.error("ime_error", t.toString(), null) } catch (_: Throwable) {}
                    }
                }
            }
        }
    }

    override fun onCreateInputView(): View {
        val engine = flutterEngine ?: return View(this)

        // ── TextureView: 뷰 계층 내 인라인 렌더링 → 이중 버퍼 swap 깜빡임 없음 ──
        val textureView = FlutterTextureView(this)
        flutterView = FlutterView(this, textureView).also { fv ->
            fv.attachToFlutterEngine(engine)
        }

        // SharedPreferences에서 실제 키보드 높이 읽기
        // Flutter는 int를 Long으로 저장하므로 getLong 사용
        val density = resources.displayMetrics.density
        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val heightDpValue = storedHeightDp(prefs)
        val keyboardHeight = (heightDpValue * density).toInt()

        // IME 윈도우 높이를 keyboardHeight로만 고정 (네비게이션 바 패딩 추가 시 앱 화면을 과도하게 가림)
        val container = FrameLayout(this)
        container.addView(
            flutterView,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                keyboardHeight
            )
        )
        keyboardContainer = container
        return container
    }

    /** Flutter에서 높이 변경 시 네이티브 뷰 높이를 동기화 */
    private fun updateViewHeight(heightDp: Int) {
        val px = (heightDp * resources.displayMetrics.density).toInt()
        val fv = flutterView ?: return
        val lp = fv.layoutParams as? FrameLayout.LayoutParams ?: return
        if (lp.height != px) {
            lp.height = px
            fv.layoutParams = lp
        }
    }

    private fun getNavBarHeightDp(): Int {
        return try {
            val density = resources.displayMetrics.density
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val wm = getSystemService(WINDOW_SERVICE) as? WindowManager
                    ?: return 0
                val insets = wm.currentWindowMetrics.windowInsets
                val navInsets = insets.getInsets(WindowInsets.Type.navigationBars())
                (navInsets.bottom / density).toInt()
            } else {
                val resourceId = resources.getIdentifier("navigation_bar_height", "dimen", "android")
                if (resourceId > 0) (resources.getDimensionPixelSize(resourceId) / density).toInt() else 0
            }
        } catch (e: Exception) {
            0
        }
    }

    override fun onStartInput(info: EditorInfo?, restarting: Boolean) {
        super.onStartInput(info, restarting)
        // 새 입력 필드 → 커서 예측 상태를 실제 위치로 리셋
        expectedSelStart = info?.initialSelStart ?: -1
        expectedSelEnd = info?.initialSelEnd ?: -1
        composingLen = 0
        expectedQueue.clear()
        recentExpected.clear()
        pendingActions.clear()
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        flutterEngine?.lifecycleChannel?.appIsResumed()
        // 새 입력 필드 포커스 시 Flutter 컴포저 상태 초기화
        // imeAction도 함께 전달하여 엔터키 동작을 앱에 맞게 자동 전환
        val imeAction = (info?.imeOptions ?: EditorInfo.IME_ACTION_NONE) and EditorInfo.IME_MASK_ACTION
        channel?.invokeMethod("reset", mapOf("imeAction" to imeAction))
        // 초기 커서를 안 알려주는 입력란(initialSelStart = -1)이면 ExtractedText로
        // 시드 시도. 예측이 미시드인 채로 남으면 자체 편집 판별이 늦어진다.
        if (expectedSelStart < 0) {
            try {
                val et = currentInputConnection?.getExtractedText(
                    android.view.inputmethod.ExtractedTextRequest(), 0)
                if (et != null && et.selectionStart >= 0) {
                    expectedSelStart = et.startOffset + et.selectionStart
                    expectedSelEnd = et.startOffset + et.selectionEnd
                }
            } catch (_: Exception) {
                // 일부 앱은 ExtractedText 미지원 — 미시드 유지(콜백에서 시드됨)
            }
        }
        // 설정에서 높이가 바뀌었을 수 있으므로 매번 동기화
        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val heightDp = storedHeightDp(prefs)
        updateViewHeight(heightDp)
        // 네비게이션 바 높이를 Flutter에 전달 (Flutter 엔진 준비 후 전송)
        val navHeight = getNavBarHeightDp()
        mainHandler.postDelayed({
            channel?.invokeMethod("setNavBarHeight", mapOf("height" to navHeight))
        }, 200)
    }

    override fun onUpdateSelection(
        oldSelStart: Int, oldSelEnd: Int,
        newSelStart: Int, newSelEnd: Int,
        candidatesStart: Int, candidatesEnd: Int
    ) {
        super.onUpdateSelection(oldSelStart, oldSelEnd, newSelStart, newSelEnd, candidatesStart, candidatesEnd)
        try {

        // 1) 큐에 쌓아 둔 "우리가 예측한 커서 위치" 중 하나와 맞으면 자체 편집이
        //    반영된 것. 그 지점까지(합쳐져 건너뛴 앞선 예측들 포함) 소비하고 끝낸다.
        //    콜백이 편집과 1:1로 오지 않아도(합쳐짐·지연·누락) 정확히 구분된다.
        run {
            var matchIdx = -1
            for (i in expectedQueue.indices) {
                val s = expectedQueue[i]
                if (s[0] == newSelStart && s[1] == newSelEnd) { matchIdx = i; break }
            }
            if (matchIdx >= 0) {
                repeat(matchIdx + 1) { expectedQueue.removeFirst() }
                expectedSelStart = newSelStart
                expectedSelEnd = newSelEnd
                return
            }
        }
        // 2) 큐가 비었어도 현재 예측 위치와 같다면 이미 동기화된 상태 → 무시.
        if (newSelStart == expectedSelStart && newSelEnd == expectedSelEnd) {
            return
        }
        // 2.5) 이미 소비한 예측 위치와 같다 → 늦게/중복 도착한 콜백.
        //      사용자 이동으로 오인해 조합을 끊으면 음절이 쪼개진다.
        if (recentExpected.any { it[0] == newSelStart && it[1] == newSelEnd }) {
            return
        }
        // 2.7) 예측이 아직 시드되지 않았다면(초기 커서를 안 알려주는 입력란)
        //      자체 편집인지 판별할 수 없다. 리셋하지 말고 위치만 받아들인다 —
        //      여기서 리셋하면 키를 누를 때마다 조합이 끊겨 음절이 쪼개졌다.
        if (expectedSelStart < 0) {
            expectedSelStart = newSelStart
            expectedSelEnd = newSelEnd
            return
        }
        // 3) 어떤 예측과도 안 맞는다 → 사용자가 직접 커서를 옮긴 것.
        //    남은 예측을 모두 버리고(이제 무의미), composing을 확정한 뒤
        //    composer를 초기화해 다음 글자가 "진짜 커서 위치"에서 조합되게 한다.
        expectedQueue.clear()
        recentExpected.clear()
        if (composingLen > 0 || (candidatesStart >= 0 && candidatesEnd >= 0)) {
            currentInputConnection?.finishComposingText()
        }
        composingLen = 0
        channel?.invokeMethod("cursorMoved", null)
        expectedSelStart = newSelStart
        expectedSelEnd = newSelEnd
        } catch (t: Throwable) {
            android.util.Log.e("StyloKey", "onUpdateSelection error", t)
        }
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        super.onFinishInputView(finishingInput)
        flutterEngine?.lifecycleChannel?.appIsPaused()
    }

    override fun onDestroy() {
        flutterView?.detachFromFlutterEngine()
        flutterEngine?.destroy()
        flutterEngine = null
        super.onDestroy()
    }
}
