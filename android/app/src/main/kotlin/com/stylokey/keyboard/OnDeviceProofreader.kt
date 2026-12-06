package com.stylokey.keyboard

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.common.util.concurrent.ListenableFuture
import com.google.mlkit.genai.common.DownloadCallback
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.proofreading.Proofreader
import com.google.mlkit.genai.proofreading.ProofreaderOptions
import com.google.mlkit.genai.proofreading.Proofreading
import com.google.mlkit.genai.proofreading.ProofreadingRequest
import java.util.concurrent.Executors

/**
 * 기기 내 한국어 맞춤법 교정 (ML Kit GenAI Proofreading, Gemini Nano).
 *
 * AICore 가 있는 기기(샤오미 14T Pro/15/15T/17, 픽셀 9+, 갤럭시 S24+ 등)에서만 동작한다.
 * 그 외 기기는 status 가 UNAVAILABLE 로 오고, Dart 쪽이 클라우드 교정으로 넘어간다.
 * 모델은 처음 한 번 내려받아야 하며(수백 MB, AICore 가 관리) 그동안은 DOWNLOADING 을 돌려준다.
 */
class OnDeviceProofreader(private val context: Context) {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var client: Proofreader? = null
    private var downloading = false

    private fun proofreader(): Proofreader {
        client?.let { return it }
        val options = ProofreaderOptions.builder(context)
            .setInputType(ProofreaderOptions.InputType.KEYBOARD)
            .setLanguage(ProofreaderOptions.Language.KOREAN)
            .build()
        return Proofreading.getClient(options).also { client = it }
    }

    private fun <T> ListenableFuture<T>.then(onDone: (Result<T>) -> Unit) {
        addListener({
            val r = try { Result.success(get()) } catch (e: Throwable) { Result.failure(e) }
            main.post { onDone(r) }
        }, executor)
    }

    /** "unavailable" | "downloadable" | "downloading" | "available" | "error:<msg>" */
    fun status(cb: (String) -> Unit) {
        try {
            proofreader().checkFeatureStatus().then { r ->
                cb(r.fold({ statusName(it) }, { "error:${it.message}" }))
            }
        } catch (e: Throwable) {
            cb("error:${e.message}")
        }
    }

    private fun statusName(s: Int): String = when (s) {
        FeatureStatus.AVAILABLE -> "available"
        FeatureStatus.DOWNLOADABLE -> "downloadable"
        FeatureStatus.DOWNLOADING -> "downloading"
        else -> "unavailable"
    }

    /** 모델 내려받기를 시작한다. 이미 진행 중이면 그대로 둔다. 완료/실패는 cb 로. */
    fun download(cb: (Boolean, String) -> Unit) {
        if (downloading) { cb(false, "downloading"); return }
        downloading = true
        try {
            proofreader().downloadFeature(object : DownloadCallback {
                override fun onDownloadStarted(bytesToDownload: Long) {}
                override fun onDownloadProgress(totalBytesDownloaded: Long) {}
                override fun onDownloadFailed(e: GenAiException) {
                    downloading = false
                    main.post { cb(false, e.message ?: "download_failed") }
                }
                override fun onDownloadCompleted() {
                    downloading = false
                    main.post { cb(true, "") }
                }
            })
        } catch (e: Throwable) {
            downloading = false
            cb(false, e.message ?: "download_failed")
        }
    }

    /** 교정 실행. 성공이면 (true, 교정문), 실패면 (false, 사유). */
    fun correct(text: String, cb: (Boolean, String) -> Unit) {
        try {
            val request = ProofreadingRequest.builder(text).build()
            proofreader().runInference(request).then { r ->
                r.fold(
                    { res ->
                        val best = res.results.firstOrNull()?.text
                        if (best.isNullOrBlank()) cb(false, "empty") else cb(true, best)
                    },
                    { cb(false, it.message ?: "inference_failed") },
                )
            }
        } catch (e: Throwable) {
            cb(false, e.message ?: "inference_failed")
        }
    }

    fun close() {
        try { client?.close() } catch (_: Throwable) {}
        client = null
        executor.shutdown()
    }
}
