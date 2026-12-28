package app.vibedeck

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import java.io.File
import java.io.FileOutputStream

/** Receives the APK in chunks and hands it to the installer, which only accepts the same signature as the current app. */
class Update(private val ctx: Context, private val size: Int, private val sha: ByteArray) {
    private val file = File(ctx.cacheDir, "update.apk")
    private val out = FileOutputStream(file)
    private var got = 0
    val progress get() = got * 100 / size

    init { require(size in 1..200_000_000) }

    /** true when everything has arrived. */
    fun add(b: ByteArray): Boolean {
        got += b.size
        require(got <= size)
        out.write(b)
        if (got < size) return false
        out.close()
        return true
    }

    fun cancel() { runCatching { out.close() }; file.delete() }

    fun install() {
        val bytes = file.readBytes()
        file.delete()
        require(DeckCrypto.sha256(bytes).contentEquals(sha))
        val installer = ctx.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(ctx.packageName)
        if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        installer.openSession(installer.createSession(params)).use { s ->
            s.openWrite("app", 0, bytes.size.toLong()).use { it.write(bytes); s.fsync(it) }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            s.commit(PendingIntent.getBroadcast(ctx, 1, Intent(ctx, UpdateReceiver::class.java), flags).intentSender)
        }
    }

    companion object {
        var onFailure: (String) -> Unit = {}
        fun allowed(ctx: Context) = ctx.packageManager.canRequestPackageInstalls()
        fun askPermission(ctx: Context) = ctx.startActivity(
            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + ctx.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

class UpdateReceiver : BroadcastReceiver() {
    @Suppress("DEPRECATION")
    override fun onReceive(ctx: Context, i: Intent) {
        when (i.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> i.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)?.let { ctx.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            PackageInstaller.STATUS_SUCCESS -> {}
            PackageInstaller.STATUS_FAILURE_ABORTED -> Update.onFailure(L("Update canceled"))
            else -> Update.onFailure(L("Android refused the update"))
        }
    }
}
