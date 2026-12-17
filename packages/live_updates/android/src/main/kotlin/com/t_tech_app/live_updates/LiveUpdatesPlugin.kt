package com.t_tech_app.live_updates

import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry

/**
 * Registration entry point required by Flutter.
 *
 * All functionality is exposed to Dart through JNIgen-generated bindings to
 * [LiveUpdatesBridge], not through platform channels. The plugin only provides
 * the context, the engines, the activity, tap intents and permission results.
 */
class LiveUpdatesPlugin :
    FlutterPlugin,
    ActivityAware,
    PluginRegistry.NewIntentListener,
    PluginRegistry.RequestPermissionsResultListener,
    ActivityPluginBinding.OnSaveInstanceStateListener {
    private var binding: ActivityPluginBinding? = null
    private var engineId = 0L

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        engineId = binding.engineId
        LiveUpdatesBridge.engineAttached(
            binding.applicationContext,
            binding.engineId,
            LiveUpdatesBackgroundRunner.registeringPlugins,
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        LiveUpdatesBridge.engineDetached(binding.engineId)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        LiveUpdatesBridge.activity = binding.activity
        binding.addOnNewIntentListener(this)
        binding.addRequestPermissionsResultListener(this)
        binding.addOnSaveStateListener(this)
        // The intent that started the activity: a tap there is the launch tap
        // of this engine's Dart program. Read now; delivered once it is known
        // that the activity is new (onRestoreInstanceState, which
        // FlutterActivity calls right after this, before Dart runs).
        LiveUpdatesBridge.activityAttached(engineId)
        LiveUpdatesBridge.launchIntent(binding.activity.intent)
        // Hosts that do not pass the saved state to plugins: taken as new.
        Handler(Looper.getMainLooper()).post { LiveUpdatesBridge.launchIntentDecided(false) }
        // Presses queued while the app was in the background.
        LiveUpdatesBridge.deliverQueuedActions()
    }

    override fun onSaveInstanceState(bundle: Bundle) {}

    // A saved state means the system created the activity again with the
    // intent that first started it (after the process ended in the
    // background, for example): its tap or press was handled then.
    override fun onRestoreInstanceState(bundle: Bundle?) =
        LiveUpdatesBridge.launchIntentDecided(bundle != null)

    override fun onDetachedFromActivity() {
        detach()
        // The activity is gone: a prompt that was showing gets no result.
        LiveUpdatesBridge.permissionPromptGone()
    }

    private fun detach() {
        binding?.removeOnNewIntentListener(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding?.removeOnSaveStateListener(this)
        binding = null
        LiveUpdatesBridge.activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    // The prompt survives a configuration change; its result still arrives.
    override fun onDetachedFromActivityForConfigChanges() = detach()

    override fun onNewIntent(intent: Intent): Boolean {
        LiveUpdatesBridge.handleIntent(intent, false)
        return false
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != LiveUpdatesBridge.PERMISSION_REQUEST_CODE) return false
        LiveUpdatesBridge.permissionResult(
            grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED,
        )
        return true
    }
}
