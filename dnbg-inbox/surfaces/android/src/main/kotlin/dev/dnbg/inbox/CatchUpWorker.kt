package dev.dnbg.inbox

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf

/** Brings one machine's notifications in line with its list, trying again with growing pauses until the machine answers. */
class CatchUpWorker(context: Context, parameters: WorkerParameters, private val inbox: Inbox) : CoroutineWorker(context, parameters) {
    constructor(context: Context, parameters: WorkerParameters) : this(context, parameters, (context.applicationContext as InboxApp).inbox)

    override suspend fun doWork(): Result =
        if (inbox.catchUp(inputData.getString(HOST)!!)) Result.success() else Result.retry()

    companion object {
        private const val HOST = "host"

        /** Starts a job for each of [hosts], in place of one that still waits: its pause may have grown long. */
        fun start(context: Context, hosts: List<String>) {
            for (host in hosts) {
                WorkManager.getInstance(context).enqueueUniqueWork(
                    "catch up with $host",
                    ExistingWorkPolicy.REPLACE,
                    OneTimeWorkRequestBuilder<CatchUpWorker>()
                        .setInputData(workDataOf(HOST to host))
                        .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                        .build(),
                )
            }
        }
    }
}
