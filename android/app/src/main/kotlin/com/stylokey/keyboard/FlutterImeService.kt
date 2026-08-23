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
    // 조합 중이던 음절이 제멋대로 확정되어 버린다. 우리가 만든 편집의 결과를
    // 예측해 두고, 예측과 맞거나 아직 반영되지 않은 편집이 남아 있으면 무시한다.
    private var expectedSelStart = -1
    private var expectedSelEnd = -1
    private var composingLen = 0
    private var selfEditsInFlight = 0

    /** composing 영역이 [text]로 확정 커밋됨 */
    private fun expectCommit(text: String) {
        selfEditsInFlight++
        if (expectedSelEnd < 0) return
        expectedSelEnd = expectedSelEnd - composingLen + text.length
        expectedSelStart = expectedSelEnd
        composingLen = 0
    }

    /** composing 영역이 [text]로 교체됨 (빈 문자열이면 조합 종료) */
    private fun expectCompose(text: String) {
        selfEditsInFlight++
        if (expectedSelEnd < 0) return
        expectedSelEnd = expectedSelEnd - composingLen + text.length
        expectedSelStart = expectedSelEnd
        composingLen = text.length
    }

    /** 커서 앞 [n]글자 삭제 */
    private fun expectDelete(n: Int) {
        selfEditsInFlight++
        if (expectedSelEnd < 0) return
        val d = minOf(n, expectedSelEnd)
        expectedSelEnd -= d
        expectedSelStart = expectedSelEnd
        composingLen = maxOf(0, composingLen - d)
    }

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
                    when (call.method) {
                        "commitText" -> {
                            val text = call.argument<String>("text") ?: ""
                            expectCommit(text)
                            withInputConnection { ic -> ic.commitText(text, 1) }
                            result.success(null)
                        }
                        "setComposingText" -> {
                            val text = call.argument<String>("text") ?: ""
                            expectCompose(text)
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
                            selfEditsInFlight--  // 배치 1회 = 편집 1회로 계산
                            withInputConnection { ic ->
                                ic.beginBatchEdit()
                                if (commit.isNotEmpty()) ic.commitText(commit, 1)
                                if (composing.isEmpty()) ic.finishComposingText()
                                else ic.setComposingText(composing, 1)
                                ic.endBatchEdit()
                            }
                            result.success(null)
                        }
                        // 더블탭 업그레이드용: 기존 composing/committed 글자를 지우고 새 글자로 교체
                        "replaceComposing" -> {
                            val newText = call.argument<String>("text") ?: ""
                            expectCompose("")   // finishComposingText
                            expectDelete(1)
                            expectCompose(newText)
                            selfEditsInFlight -= 2  // 배치 1회 = 편집 1회로 계산
                            withInputConnection { ic ->
                                ic.beginBatchEdit()
                                ic.finishComposingText()          // 현재 composing 확정
                                ic.deleteSurroundingText(1, 0)    // 확정된 글자 삭제
                                if (newText.isNotEmpty()) {
                                    ic.setComposingText(newText, 1) // 새 글자 composing으로 설정
                                }
                                ic.endBatchEdit()
                            }
                            result.success(null)
                        }
                        // 자판 전환 시 composing을 원자적으로 commit + 종료
                        "switchModeCommit" -> {
                            val text = call.argument<String>("text") ?: ""
                            expectCommit(text)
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
                            withInputConnection { ic -> ic.deleteSurroundingText(1, 0) }
                            result.success(null)
                        }
                        "updateKeyboardHeight" -> {
                            val heightDp = call.argument<Int>("height") ?: 350
                            updateViewHeight(heightDp)
                            result.success(null)
                        }
                        "getTextBeforeCursor" -> {
                            val length = call.argument<Int>("length") ?: 100
                            withInputConnection { ic ->
                                val text = ic.getTextBeforeCursor(length, 0)
                                result.success(text?.toString() ?: "")
                            }
                        }
                        "replaceTextBeforeCursor" -> {
                            val oldLen = call.argument<Int>("oldLen") ?: 0
                            val newText = call.argument<String>("newText") ?: ""
                            expectDelete(oldLen)
                            expectCommit(newText)
                            selfEditsInFlight--  // 배치 1회 = 편집 1회로 계산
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
        val storedHeightDp = prefs.getLong("flutter.keyboardHeight", 350L).toInt()
        val keyboardHeight = (storedHeightDp * density).toInt()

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
        selfEditsInFlight = 0
        pendingActions.clear()
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        flutterEngine?.lifecycleChannel?.appIsResumed()
        // 새 입력 필드 포커스 시 Flutter 컴포저 상태 초기화
        // imeAction도 함께 전달하여 엔터키 동작을 앱에 맞게 자동 전환
        val imeAction = (info?.imeOptions ?: EditorInfo.IME_ACTION_NONE) and EditorInfo.IME_MASK_ACTION
        channel?.invokeMethod("reset", mapOf("imeAction" to imeAction))
        // 설정에서 높이가 바뀌었을 수 있으므로 매번 동기화
        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val heightDp = prefs.getLong("flutter.keyboardHeight", 350L).toInt()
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

        // 1) 우리가 만든 편집의 결과가 그대로 도착 → 최신 상태를 따라잡았다.
        if (newSelStart == expectedSelStart && newSelEnd == expectedSelEnd) {
            selfEditsInFlight = 0
            return
        }
        // 2) 아직 반영되지 않은 자체 편집이 남아 있다 → 뒤늦게 도착한(stale) 콜백이므로 무시.
        //    빠르게 타이핑할 때 이 콜백을 커서 이동으로 오인해 조합이 끊기던 문제.
        if (selfEditsInFlight > 0) {
            selfEditsInFlight--
            return
        }
        // 3) 여기까지 왔다면 사용자가 직접 커서를 옮긴 것.
        //    composing 영역이 있는 상태에서 커서가 composing 끝 밖으로 이동했으면
        //    composing 확정 + composer 초기화.
        if (candidatesStart >= 0 && candidatesEnd >= 0 &&
            (newSelStart != newSelEnd || newSelEnd != candidatesEnd)) {
            currentInputConnection?.finishComposingText()
            composingLen = 0
            channel?.invokeMethod("cursorMoved", null)
        }
        expectedSelStart = newSelStart
        expectedSelEnd = newSelEnd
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
