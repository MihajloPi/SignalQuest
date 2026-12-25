// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package io.github.mihajlopi.signalquest

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/** Checks for thunderstorms while the app is closed, with the same Dart code as the app. */
class StormJob : JobService() {
    private var engine: FlutterEngine? = null

    override fun onStartJob(params: JobParameters): Boolean {
        val loader = FlutterInjector.instance().flutterLoader()
        val flutter = FlutterEngine(this)
        engine = flutter
        MethodChannel(flutter.dartExecutor.binaryMessenger, "io.github.mihajlopi.signalquest/storm")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "notify" -> {
                        StormNotice.show(this, call.arguments())
                        result.success(null)
                    }
                    "done" -> {
                        result.success(null)
                        mainExecutor.execute { finish(params) }
                    }
                    else -> result.notImplemented()
                }
            }
        flutter.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(),
                "package:signalquest/storm_job.dart",
                "stormCheck",
            )
        )
        return true
    }

    private fun finish(params: JobParameters) {
        engine?.destroy()
        engine = null
        jobFinished(params, false)
    }

    /** Android takes the time or the network away. */
    override fun onStopJob(params: JobParameters): Boolean {
        engine?.destroy()
        engine = null
        return false // the next period is soon enough
    }

    companion object {
        private const val ID = 1
        private const val PERIOD_MS = 15 * 60 * 1000L // the shortest that Android allows

        fun schedule(context: Context, isOn: Boolean) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (!isOn) {
                scheduler.cancel(ID)
            } else if (scheduler.getPendingJob(ID) == null) {
                scheduler.schedule(
                    JobInfo.Builder(ID, ComponentName(context, StormJob::class.java))
                        .setPeriodic(PERIOD_MS)
                        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                        .setPersisted(true)
                        .build()
                )
            }
        }
    }
}
