package br.vidaministerio.vida_ministerio

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vida_ministerio/atualizacao")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Pasta onde o APK baixado é gravado (a mesma do FileProvider).
                    "pasta" -> result.success(cacheDir.absolutePath)
                    // Abre o instalador do Android com o APK baixado. Retorna false se antes
                    // é preciso permitir "instalar apps desconhecidos" (abre essa tela).
                    "instalarApk" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                )
                            )
                            result.success(false)
                        } else {
                            val arquivo = File(call.argument<String>("caminho")!!)
                            val uri = FileProvider.getUriForFile(this, "$packageName.atualizacao", arquivo)
                            startActivity(
                                Intent(Intent.ACTION_VIEW)
                                    .setDataAndType(uri, "application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            )
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
