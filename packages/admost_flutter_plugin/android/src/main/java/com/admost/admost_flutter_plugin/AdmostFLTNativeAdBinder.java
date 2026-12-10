package com.admost.admost_flutter_plugin;

import admost.sdk.AdMostViewBinder;

public class AdmostFLTNativeAdBinder {

    private static AdmostFLTNativeAdBinder sInstance;
    private AdmostFLTNativeAdBinder(){}

    private AdMostViewBinder binder;

    public static AdmostFLTNativeAdBinder getInstance() {
        if(sInstance == null){
            sInstance = new AdmostFLTNativeAdBinder();
        }
        return sInstance;
    }

    public void setBinder(AdMostViewBinder binder) {
        this.binder = binder;
    }

    public AdMostViewBinder getBinder() {
        return binder;
    }
}