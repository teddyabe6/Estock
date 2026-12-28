package et.suqe.bank_messages

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.util.Log
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * What a message's own few seconds are too short for: trying again once there is a connection, and
 * every hour a look for messages missed while the phone was off, with a word to the server that
 * this phone is still there.
 */
class PassOnJob : JobService() {
    override fun onStartJob(job: JobParameters): Boolean {
        thread(name = "bank-messages") {
            val isHourly = job.jobId == HOURLY
            val isDone = try {
                Phone(applicationContext).look(evenIfNothing = isHourly)
            } catch (problem: Exception) {
                // Makers of phones change what the inbox does. The app goes on without it.
                Log.w("Suqe", "The bank's messages could not be looked through", problem)
                false
            }
            // The next hour comes by itself.
            jobFinished(job, !isDone && !isHourly)
            if (!isDone && isHourly) soon(applicationContext)
        }
        return true
    }

    /** The connection went, or Android wants the phone back: again later. */
    override fun onStopJob(job: JobParameters): Boolean = job.jobId != HOURLY

    companion object {
        // Numbers nothing else in the app uses.
        private const val SOON = 71_201
        private const val HOURLY = 71_202

        private fun scheduler(context: Context) =
            context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler

        private fun job(context: Context, id: Int) =
            JobInfo.Builder(id, ComponentName(context, PassOnJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)

        /** As soon as there is a connection, and again until it is done. */
        fun soon(context: Context) {
            scheduler(context).schedule(
                job(context, SOON)
                    .setBackoffCriteria(TimeUnit.SECONDS.toMillis(15), JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                    .build(),
            )
        }

        fun everyHour(context: Context) {
            val scheduler = scheduler(context)
            // Set again it would start its hour again, each time the app is opened.
            if (scheduler.allPendingJobs.any { it.id == HOURLY }) return
            scheduler.schedule(job(context, HOURLY).setPeriodic(TimeUnit.HOURS.toMillis(1)).build())
        }

        fun stop(context: Context) {
            scheduler(context).cancel(SOON)
            scheduler(context).cancel(HOURLY)
        }
    }
}
