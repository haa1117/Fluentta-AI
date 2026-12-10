# Picked up by the Flutter Gradle plugin for release builds.
-keepattributes *Annotation*
-keepattributes Signature
-keepattributes EnclosingMethod
-keepattributes SourceFile,LineNumberTable

# WorkManager + Room. Pixel 7a release crash:
# Unable to get provider InitializationProvider
# Caused by: Failed to create an instance of androidx.work.impl.WorkDatabase
# Room looks up WorkDatabase_Impl by Class.forName + zero-arg ctor; R8 full
# mode strips the ctor unless it is named here (Room 2.2.5's own rule does
# not). WorkManager creates InputMergers the same way.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }
-dontwarn androidx.room.paging.**

# AdMost reports ad revenue to Firebase Analytics from its own SDK.
-keep class com.google.firebase.analytics.FirebaseAnalytics { public *; }

# AdMost asks "is this class available?" by name before it uses Google Play
# services. A renamed class reads as missing: no GMS, no AdMob setup.
-keep class com.google.android.gms.ads.AbstractAdRequestBuilder
-keep class com.google.android.gms.ads.formats.UnifiedNativeAd
-keep class com.google.android.gms.appset.AppSetIdInfo
-keep class com.google.android.gms.common.GoogleApiAvailability

# The Google Mobile Ads SDK loads Remote Config by name.
-keep class com.google.firebase.remoteconfig.FirebaseRemoteConfig { public *; }

# ============================================================================
# AdMost (AMR) mediation
# Rules below follow https://admost.github.io/amrflutter/ (Android > Proguard),
# restricted to the networks this app actually ships: AdMob/AdX, InMobi,
# Pangle (TikTok), Liftoff (Vungle) and Unity Ads.
# ============================================================================
-keepattributes Exceptions, InnerClasses
-dontwarn admost.sdk.**
-keep class admost.sdk.** { *; }
-dontwarn com.amr.unity.**
-keep class com.amr.unity.** { *; }
-dontwarn admost.adserver.**
-keep class admost.adserver.** { *; }
-dontwarn com.admost.**
-keep class com.admost.** { *; }
-keep class com.admost.sdk.admob.** { *; }
-dontwarn com.admost.sdk.admob.**
-keep class android.support.v4.app.DialogFragment { *; }
-keep class android.support.v4.util.LruCache { *; }

# ADMOB / ADX / GOOGLE — the guide's block. The narrower
# `com.google.android.gms.ads.**` rule above does not cover the reflective
# SafeParcelable / DynamiteApi / UsedBy* machinery the Play Services ads
# modules rely on, which fails only in minified release builds.
-keep class com.android.vending.billing.**
-keep public class com.google.android.gms.common.internal.safeparcel.SafeParcelable { public static final *** NULL; }
-keepnames class * implements android.os.Parcelable
-keepclassmembers class * implements android.os.Parcelable { public static final *** CREATOR; }
-keep @interface com.google.android.gms.common.annotation.KeepName
-keepnames @com.google.android.gms.common.annotation.KeepName class *
-keepclassmembernames class * { @com.google.android.gms.common.annotation.KeepName *; }
-keep @interface com.google.android.gms.common.util.DynamiteApi
-keep public @com.google.android.gms.common.util.DynamiteApi class * { public <fields>; public <methods>; }
-keep public @com.google.android.gms.common.util.DynamiteApi class * { *; }
-keep class com.google.android.apps.common.proguard.UsedBy*
-keep @com.google.android.apps.common.proguard.UsedBy* class *
-keepclassmembers class * { @com.google.android.apps.common.proguard.UsedBy* *; }
-dontwarn android.security.NetworkSecurityPolicy
-dontwarn android.app.Notification

# Reflection removes RECEIVE_HTTP_ERROR from this list before any ad WebView
# starts. R8 must not inline the array or rename the field.
-keepclassmembers class androidx.webkit.WebViewClientCompat {
    private static java.lang.String[] sSupportedFeatures;
    public java.lang.String[] getSupportedFeatures();
}

# InMobi
-keepattributes SourceFile,LineNumberTable
-keep class com.inmobi.** { *; }
-dontwarn com.inmobi.**
-keep class com.google.android.gms.ads.identifier.AdvertisingIdClient { public *; }
-keep class com.google.android.gms.ads.identifier.AdvertisingIdClient$Info { public *; }
-keep class com.squareup.picasso.** { *; }
-dontwarn com.squareup.picasso.**
-dontwarn com.squareup.okhttp.**
-keep class com.moat.** { *; }
-dontwarn com.moat.**
-keep class com.integralads.avid.library.* { *; }

# Pangle (TikTok)
-dontwarn com.bytedance.**
-keep class com.bytedance.** { *; }
-keep class **.R$* { public static final int mbridge*; }

# Liftoff (Vungle)
-dontwarn com.vungle.**
-dontnote com.vungle.**
-keep class com.vungle.** { *; }
-keepclassmembers enum com.vungle.warren.** { *; }
-keepclassmembers class * extends com.vungle.warren.persistence.Memorable {
   public <init>(byte[]);
}
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keepclassmembers,allowshrinking,allowobfuscation interface * {
    @retrofit2.http.* <methods>;
}
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-dontwarn retrofit2.Platform$Java8
-dontwarn retrofit2.-KotlinExtensions
-dontwarn org.codehaus.mojo.animal_sniffer.IgnoreJRERequirement
-keepnames class okhttp3.internal.publicsuffix.PublicSuffixDatabase

# Unity Ads (com.unity3d.ads:unity-ads, pulled in transitively by
# com.admost.sdk:unity-adapter). Reflectively referenced by the AMR adapter,
# same failure mode as the other networks above.
-keep class com.unity3d.ads.** { *; }
-keep class com.unity3d.services.** { *; }
-dontwarn com.unity3d.ads.**
-dontwarn com.unity3d.services.**
-keep class com.google.ads.mediation.unity.** { *; }

# Play Install Referrer (AdMost campaign tracking)
-keep class com.android.installreferrer.** { *; }
-dontwarn com.android.installreferrer.**
