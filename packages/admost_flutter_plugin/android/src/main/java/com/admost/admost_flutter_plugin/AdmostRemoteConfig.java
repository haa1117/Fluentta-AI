package android.src.main.java.com.admost.admost_flutter_plugin;

import android.app.Activity;
import admost.sdk.base.AdMostRemoteConfig;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;

public class AdmostRemoteConfig implements MethodCallHandler {

    private Activity activity;
    private BinaryMessenger messenger;

    public AdmostRemoteConfig(Activity activity, BinaryMessenger messenger) {
        this.activity = activity;
        this.messenger = messenger;
    }

    @Override
    public void onMethodCall(MethodCall call, Result result) {
        String key = call.argument("key");

        if (call.method.equals("getBoolean")) {
            Boolean defaultValue = call.argument("defaultValue");
            result.success(AdMostRemoteConfig.getInstance().getBoolean(key, defaultValue));
        } else if (call.method.equals("getString")) {
            String defaultValue = call.argument("defaultValue");
            result.success(AdMostRemoteConfig.getInstance().getString(key, defaultValue));
        } else if (call.method.equals("getNum")) {
            Object defaultValue = call.argument("defaultValue");
            if (defaultValue instanceof Double) {
                result.success(AdMostRemoteConfig.getInstance().getDouble(key, (Double)defaultValue));
            } else if (defaultValue instanceof Integer){
                result.success(AdMostRemoteConfig.getInstance().getLong(key, Long.valueOf((Integer)defaultValue)));
            }
        }
    }
}
