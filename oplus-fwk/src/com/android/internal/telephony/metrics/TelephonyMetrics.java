/*
 * Copyright (C) 2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

package com.android.internal.telephony.metrics;

/**
 * Compatibility stub for prebuilt com.mediatek.ims (TrebleDroid ims-mtk-u).
 * Android 17 removed TelephonyMetrics from frameworks/opt/telephony, while
 * ImsRILAdapter still invokes these 5 no-op telemetry hooks.
 */
public class TelephonyMetrics {
    private static final TelephonyMetrics sInstance = new TelephonyMetrics();

    public static synchronized TelephonyMetrics getInstance() {
        return sInstance;
    }

    public void writeOnRilSolicitedResponse(int phoneId, int rilSerial, int rilError,
            int rilRequest, Object ret) {
    }

    public void writeOnRilTimeoutResponse(int phoneId, int rilSerial, int rilRequest) {
    }

    public void writeRilAnswer(int phoneId, int rilSerial) {
    }

    public void writeRilSendSms(int phoneId, int rilSerial, int tech, int format, long messageId) {
    }
}
