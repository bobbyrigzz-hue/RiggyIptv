package com.riggyiptv.app.data

import android.os.Process
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.currentCoroutineContext
import java.util.concurrent.Executors
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext

/**
 * Work nobody is waiting for, like fetching a newer list while an older one is showing: one thing at a time, on a
 * thread that only gets what the picture and the remote leave over.
 */
object Quiet {
    private class Mark : AbstractCoroutineContextElement(Mark) { companion object Key : CoroutineContext.Key<Mark> }

    private val thread = Executors.newSingleThreadExecutor { work ->
        Thread({ runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND) }; work.run() }, "riggy-quiet")
    }.asCoroutineDispatcher()

    val context: CoroutineContext = Mark() + thread

    /** Where loading is done: quietly when the caller is quiet, otherwise at once. */
    suspend fun io(): CoroutineContext = if (currentCoroutineContext()[Mark] != null) context else Dispatchers.IO
}
