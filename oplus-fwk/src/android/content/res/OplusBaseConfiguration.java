package android.content.res;

// Intentionally omit mOplusExtraConfiguration so OplusCamera's TypeFaceUtil
// catches NoSuchFieldError and falls back to Typeface.DEFAULT instead of
// hitting an uncaught NullPointerException when AOSP Configuration is not
// an instance of OplusBaseConfiguration.
public abstract class OplusBaseConfiguration {
}
