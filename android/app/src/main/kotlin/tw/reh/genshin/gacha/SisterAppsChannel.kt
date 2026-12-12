package tw.reh.genshin.gacha

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 「所有遊戲版本」頁偵測與開啟同一位開發者的其他 App，對應 Dart 端 `SisterApps`。
 * 只接受 [ALLOWED] 裡的套件，不當作可開任意 App 的通用介面。
 */
class SisterAppsChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "tw.reh.genshin.gacha/sister_apps"
        private const val TAG = "app.gameVersions"
        /** 與 Dart 端 `kGameVersions` 的套件名稱一致（test/data/game_versions_test.dart 會核對）。 */
        private val ALLOWED = setOf("tw.reh.wuwa.gacha", "tw.reh.genshin.gacha")
    }

    private val channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val pkg = call.argument<String>("package")?.takeIf { it in ALLOWED }
        val intent = pkg?.let { activity.packageManager.getLaunchIntentForPackage(it) }
        when (call.method) {
            "installStatus" -> result.success(
                mapOf(
                    "installed" to (intent != null),
                    "version" to pkg?.takeIf { intent != null }?.let(::versionName),
                ),
            )
            "launch" -> {
                if (intent == null) {
                    result.success(false)
                    return
                }
                try {
                    activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(true)
                } catch (e: ActivityNotFoundException) {
                    Log.w(TAG, "launch failed package=${call.argument<String>("package")}", e)
                    result.success(false)
                }
            }
            else -> result.notImplemented()
        }
    }

    /** [pkg] 的 versionName；讀不到時回 null（不影響是否已安裝的判斷）。 */
    private fun versionName(pkg: String): String? = try {
        val pm = activity.packageManager
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageInfo(pkg, 0)
        }
        info.versionName
    } catch (e: PackageManager.NameNotFoundException) {
        Log.w(TAG, "versionName not found package=$pkg", e)
        null
    }

    /** 解除 channel handler。 */
    fun detach() = channel.setMethodCallHandler(null)
}
