package com.aidenlive.castle

import android.app.Application

class CastleApplication : Application() {
    /** Process-wide dependencies. Created once; no DI framework (keeps dependencies minimal). */
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
    }
}
