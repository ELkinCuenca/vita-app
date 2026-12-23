package com.example.vita_app

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    // "Atrás" sin rutas de Flutter que cerrar (pantalla del traductor): la app
    // pasa a segundo plano en vez de terminar la Activity (el comportamiento
    // por defecto llama a finish()). flutter_embed_unity carga Unity una vez
    // por proceso, y al recrear la Activity podría no volver a mostrarse.
    override fun popSystemNavigator(): Boolean {
        moveTaskToBack(true)
        return true
    }
}
