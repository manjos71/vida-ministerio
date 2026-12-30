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
    /// Resposta pendente do pedido de permissão: sai quando a pessoa volta da tela do Android.
    private var aguardandoPermissao: MethodChannel.Result? = null

    private fun podeInstalar() =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vida_ministerio/atualizacao")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Pasta onde o APK baixado é gravado (a mesma do FileProvider).
                    "pasta" -> result.success(cacheDir.absolutePath)
                    // Se o app já pode instalar apps (permissão "instalar apps desconhecidos").
                    "podeInstalar" -> result.success(podeInstalar())
                    // Abre a tela da permissão e responde, quando a pessoa volta, se ela foi dada.
                    "pedirPermissao" -> {
                        if (podeInstalar()) {
                            result.success(true)
                        } else {
                            aguardandoPermissao?.success(false)
                            aguardandoPermissao = result
                            @Suppress("DEPRECATION")
                            startActivityForResult(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ),
                                PEDIDO_PERMISSAO
                            )
                        }
                    }
                    // Abre o instalador do Android com o APK baixado. False se falta a permissão.
                    "instalarApk" -> {
                        if (!podeInstalar()) {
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

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PEDIDO_PERMISSAO) {
            aguardandoPermissao?.success(podeInstalar())
            aguardandoPermissao = null
        }
    }

    companion object {
        private const val PEDIDO_PERMISSAO = 4701
    }
}
