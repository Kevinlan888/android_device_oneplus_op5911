package com.oplus.util;

public final class OplusTypeCastingHelper {
    private OplusTypeCastingHelper() {}

    @SuppressWarnings("unchecked")
    public static <T> T typeCasting(Class<T> type, Object object) {
        if (object != null && type != null && type.isInstance(object)) {
            return (T) object;
        }
        return null;
    }
}
