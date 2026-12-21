package io.github.kareem2323.aetheromni

import android.content.Context
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import io.github.kareem2323.aetheromni.core.*
import java.io.FileInputStream
import java.nio.channels.FileChannel
import kotlin.math.sqrt

internal const val hasTopics = true

internal fun openModel(context: Context): SentenceModel = MiniLM(context.applicationContext)

/** Bundled, version-pinned ARM64 model. No network, native work on the
 * requesting coroutine's worker only. No model is loaded on application startup. */
private class MiniLM(context: Context) : SentenceModel {
    private val tokenizer = WordPiece(context.assets.open("topics/vocab.txt").bufferedReader().use { it.readLines() })
    private val env = OrtEnvironment.getEnvironment()
    private val session = context.assets.openFd("topics/model.onnx").use { file ->
        val map = FileInputStream(file.fileDescriptor).use { stream ->
            stream.channel.map(FileChannel.MapMode.READ_ONLY, file.startOffset, file.declaredLength)
        }
        OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(2)
            options.setInterOpNumThreads(1)
            options.addConfigEntry("session.intra_op.allow_spinning", "0")
            options.addConfigEntry("session.inter_op.allow_spinning", "0")
            options.setCPUArenaAllocator(false)
            options.setMemoryPatternOptimization(false)
            env.createSession(map, options)
        }
    }

    override fun vector(passage: String): FloatArray {
        val ids = tokenizer.tokenize(passage)
        // Dynamic length, one sequence, no padding tokens. Pool only the
        // supplied tokens, then normalise before the cosine comparison.
        fun tensor(words: LongArray) = OnnxTensor.createTensor(env, arrayOf(words))
        tensor(ids).use { input ->
            tensor(LongArray(ids.size) { 1L }).use { mask ->
                tensor(LongArray(ids.size)).use { types ->
                    val features = mapOf("input_ids" to input, "attention_mask" to mask, "token_type_ids" to types)
                    session.run(features).use { result ->
                        val out = (result[0] as OnnxTensor).floatBuffer
                        check(out.remaining() == ids.size * 384)
                        val mean = FloatArray(384)
                        repeat(ids.size) {
                            for (i in mean.indices) mean[i] += out.get() / ids.size
                        }
                        var sum = 0f
                        for (v in mean) sum += v*v
                        require(sum.isFinite() && sum > 0f)
                        val norm = sqrt(sum)
                        return FloatArray(mean.size) { mean[it] / norm }
                    }
                }
            }
        }
    }

    override fun close() = session.close()
}
