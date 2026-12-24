package com.chenyilong.rncylcronet

import com.facebook.react.ReactPackage
import com.facebook.react.bridge.NativeModule
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.uimanager.ViewManager

class CylCronetPackage : ReactPackage {
    override fun createNativeModules(reactContext: ReactApplicationContext): List<NativeModule> =
        listOfNotNull(CylCronetModule(reactContext), engineModule(reactContext))

    /** Present only when the app set the Gradle property `cylEnginesVersion` (the engines are then compiled in). */
    private fun engineModule(reactContext: ReactApplicationContext): NativeModule? = try {
        Class.forName("com.chenyilong.rncylcronet.CylHttpClientModule")
            .getConstructor(ReactApplicationContext::class.java).newInstance(reactContext) as NativeModule
    } catch (_: ClassNotFoundException) {
        null
    }

    override fun createViewManagers(reactContext: ReactApplicationContext): List<ViewManager<*, *>> = emptyList()
}
