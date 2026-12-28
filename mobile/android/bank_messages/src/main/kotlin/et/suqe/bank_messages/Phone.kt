package et.suqe.bank_messages

import android.annotation.SuppressLint
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.provider.Telephony
import java.io.File
import java.util.concurrent.TimeUnit
import org.json.JSONArray
import org.json.JSONObject

/** This phone: its permission, its inbox, and whether the bank's messages are read on it. */
internal class Phone(context: Context) {
    private val context = context.applicationContext
    private val box = Box(File(this.context.noBackupFilesDir, "bank_messages.json"))

    // ------------------------------------------------------------------ //
    // Messages
    // ------------------------------------------------------------------ //

    /** Whether a message from [sender] is any of our business. */
    fun reads(sender: String?): Boolean = box.open {
        it.optBoolean(Box.ON) && BankReader(it.getJSONObject(Box.RULES)).isFromABank(sender)
    }

    /** One message, just come. */
    fun came(message: Message) {
        if (!box.take(listOf(message), System.currentTimeMillis())) return
        // Asked for first: whatever happens to this attempt, it is tried again.
        PassOnJob.soon(context)
        PassOnJob.everyHour(context)
        passOn(evenIfNothing = false)
    }

    /** Messages that came while nobody was looking, then everything that waits. */
    fun look(evenIfNothing: Boolean): Boolean {
        val now = System.currentTimeMillis()
        val (isOn, from) = box.open { it.optBoolean(Box.ON) to it.optLong(Box.LOOKED_UNTIL, now) }
        if (!isOn) {
            turnOffHere()
            return true
        }
        // A phone that may not read messages has to go quiet: its shop must not think that all is
        // well, and wait for money that nobody will tell of.
        if (!hasPermission()) return passOn(evenIfNothing = false)

        // The inbox as far back as the server takes a message, and a little before the last look.
        val since = maxOf(from - TimeUnit.MINUTES.toMillis(10), now - TimeUnit.DAYS.toMillis(4))
        val rules = box.open { JSONObject(it.getJSONObject(Box.RULES).toString()) }
        box.take(inbox(BankReader(rules), since), now)
        box.open { if (it.optBoolean(Box.ON)) it.put(Box.LOOKED_UNTIL, now) }
        return passOn(evenIfNothing)
    }

    private fun passOn(evenIfNothing: Boolean): Boolean {
        val isDone = PassOn(box).run(evenIfNothing)
        if (!box.isOn) turnOffHere()
        return isDone
    }

    /**
     * The chosen banks' messages in the inbox, oldest first. Who sent each message is looked at,
     * and the text of the banks' alone.
     */
    private fun inbox(reader: BankReader, since: Long): List<Message> {
        val resolver = context.contentResolver
        val ids = mutableListOf<Long>()
        resolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS),
            "${Telephony.Sms.DATE} >= ?",
            arrayOf(since.toString()),
            "${Telephony.Sms.DATE} ASC",
        )?.use { while (it.moveToNext()) if (reader.isFromABank(it.getString(1))) ids += it.getLong(0) }

        return ids.mapNotNull { id ->
            resolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.DATE_SENT),
                "${Telephony.Sms._ID} = ?",
                arrayOf(id.toString()),
                null,
            )?.use {
                if (!it.moveToFirst()) return@use null
                Message(it.getString(0), it.getString(1).orEmpty(), it.getLong(2), it.getLong(3).takeIf { at -> at > 0 })
            }
        }
    }

    // ------------------------------------------------------------------ //
    // On and off
    // ------------------------------------------------------------------ //

    /** Turned on: from now, by what the server gave this phone. */
    fun start(given: JSONObject): JSONObject {
        box.start(
            server = given.getString("server"),
            key = given.getString("key"),
            phone = given.getString("phone"),
            shop = given.getString("shop"),
            rules = given.getJSONObject("rules"),
            now = System.currentTimeMillis(),
        )
        turnOnHere()
        return state(given)
    }

    /** Other banks were chosen for it. */
    fun changeBanks(given: JSONObject): JSONObject {
        box.open { if (it.optBoolean(Box.ON)) box.putRules(it, given.getJSONObject("rules"), System.currentTimeMillis()) }
        return state(given)
    }

    fun stop(given: JSONObject): JSONObject {
        turnOffHere()
        PassOn(box).stop()
        return state(given)
    }

    private fun turnOnHere() {
        setReceiver(PackageManager.COMPONENT_ENABLED_STATE_ENABLED)
        PassOnJob.everyHour(context)
    }

    private fun turnOffHere() {
        setReceiver(PackageManager.COMPONENT_ENABLED_STATE_DISABLED)
        PassOnJob.stop(context)
    }

    private fun setReceiver(state: Int) {
        val receiver = ComponentName(context, MessageReceiver::class.java)
        if (context.packageManager.getComponentEnabledSetting(receiver) != state) {
            context.packageManager.setComponentEnabledSetting(receiver, state, PackageManager.DONT_KILL_APP)
        }
    }

    // ------------------------------------------------------------------ //
    // What the screen shows
    // ------------------------------------------------------------------ //

    /** Before Android 6 it was given with the app. */
    private fun hasPermission(): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
        BankMessages.permissions.all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    /**
     * How it goes, for the screen. The app says each time which version it is and where its server
     * is, which an update of it may have changed.
     */
    fun state(given: JSONObject): JSONObject {
        val all = box.open { all ->
            if (all.optBoolean(Box.ON)) {
                for (name in listOf(Box.APP, Box.SERVER)) if (given.has(name)) all.put(name, given.getString(name))
            }
            JSONObject(all.toString())
        }
        val isOn = all.optBoolean(Box.ON)
        // Its jobs and its receiver may have been lost, to an update or to another app's cleaning.
        if (isOn) turnOnHere()
        return JSONObject()
            .put("is_on", isOn)
            .put("has_permission", hasPermission())
            .put("phone", all.opt("phone"))
            .put("shop", all.opt("shop"))
            .put("name", name())
            .put("banks", if (isOn) JSONArray(Box.keys(all.getJSONObject(Box.RULES))) else JSONArray())
            .put("told_at", all.opt("told_at"))
            .put("trouble", all.opt(Box.TROUBLE))
            .put("waiting", all.optJSONArray(Box.WAITING)?.length() ?: 0)
            .put("read", all.optInt("read"))
            .put("unread", all.optJSONArray(Box.UNREAD) ?: JSONArray())
            .put("works_asleep", worksAsleep())
            // From here on Android may grey the permission out for an app from a website, until its
            // owner allows it on the app's own page in the settings.
            .put("may_be_restricted", Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
    }

    /**
     * How well the owner's own messages of the last days are read. Nothing of it is sent or kept: it
     * is for the owner to see, on this phone, that it works for their banks.
     */
    fun lookBack(given: JSONObject): JSONObject {
        val rules = box.open { it.optJSONObject(Box.RULES)?.toString() } ?: return JSONObject().put("read", 0)
        val reader = BankReader(JSONObject(rules))
        val since = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(given.optLong("days", 30))
        val money = mutableListOf<JSONObject>()
        val unread = JSONArray()
        for (message in if (hasPermission()) inbox(reader, since) else listOf()) {
            val reading = reader.read(message.sender, message.text)
            when (reading.result) {
                Reading.MONEY -> money += JSONObject()
                    .put("bank", reading.bank)
                    .put("amount", reading.amount!!.toPlainString())
                    .put("payer_name", reading.payer)
                    .put("at", message.receivedAt)
                Reading.UNREAD -> if (unread.length() < 20) {
                    unread.put(
                        JSONObject()
                            .put("bank", reading.bank)
                            .put("text", reader.hidden(message.text))
                            .put("at", message.receivedAt),
                    )
                }
            }
        }
        // The newest first, and only a few: enough to know them again.
        val last = JSONArray()
        for (index in money.lastIndex downTo maxOf(0, money.size - 3)) last.put(money[index])
        return JSONObject().put("read", money.size).put("last", last).put("unread", unread)
    }

    private fun name(): String {
        val maker = Build.MANUFACTURER.orEmpty().replaceFirstChar { it.uppercase() }
        val model = Build.MODEL.orEmpty()
        return (if (model.startsWith(maker, ignoreCase = true)) model else "$maker $model").trim().ifEmpty { "Android" }
    }

    private fun worksAsleep(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return power.isIgnoringBatteryOptimizations(context.packageName)
    }

    /** Android's own question, whether this app may work while the phone sleeps. */
    @SuppressLint("BatteryLife")
    fun askToWorkAsleep() {
        if (worksAsleep()) return
        open(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
    }

    /** This app's page in the phone's settings. */
    fun openSettings() = open(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)

    private fun open(page: String) {
        context.startActivity(
            Intent(page, Uri.fromParts("package", context.packageName, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }
}
