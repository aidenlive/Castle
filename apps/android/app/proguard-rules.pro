# Cast SDK loads the options provider by name from the manifest meta-data.
-keep class com.aidenlive.castle.data.cast.CastOptionsProvider { *; }

# Find video (ADR 0011): the page calls these bridge methods by name.
-keepclassmembers class com.aidenlive.castle.ui.findvideo.FindVideoBrowser$Bridge {
    @android.webkit.JavascriptInterface <methods>;
}
