// SPDX-License-Identifier: Apache-2.0

package com.xiaomi.renoir.radio;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Parcel;
import android.os.RemoteException;
import android.os.SystemClock;
import android.os.UserManager;
import android.util.Log;

import androidx.preference.PreferenceGroup;
import androidx.preference.SwitchPreferenceCompat;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

final class RenoirRadioPreferences implements ServiceConnection {
    private static final String TAG = "RenoirRadioPreferences";
    private static final String TUNNEL_PACKAGE = "com.qualcomm.qcrilmsgtunnel";
    private static final int SA_NSA_SWITCH = 0x8029e;
    private static final int QUERY_SA = 16;
    private static final int ALLOW_SA_AND_NSA = 0;
    private static final int DISABLE_SA = 1;
    private static final int DISABLE_NSA = 2;
    private static final int MODEM_FEATURE_CONTROL = 0x802b0;
    private static final int PRIMARY_RIL = 0;
    private static final int N28_FEATURE = 1;
    private static final int NR_CA_FEATURE = 7;
    private static final int QUERY_FEATURE = 11;
    private static final long CONFIRM_TIMEOUT_MS = 3000;
    private static final long CONFIRM_INTERVAL_MS = 250;
    private static final ExecutorService MODEM = Executors.newSingleThreadExecutor();

    private final Handler mMain = new Handler(Looper.getMainLooper());
    private final PreferenceGroup mGroup;
    private final Context mContext;
    private final int mSlot;
    private SwitchPreferenceCompat mSa;
    private SwitchPreferenceCompat mNrCa;
    private SwitchPreferenceCompat mN28;
    private IBinder mTunnel;
    private boolean mBound;
    private boolean mStarted;

    RenoirRadioPreferences(PreferenceGroup group, int slot) {
        mGroup = group;
        mContext = group.getContext();
        mSlot = slot;
    }

    void start() {
        if (mContext.getSystemService(UserManager.class)
                .hasUserRestriction(UserManager.DISALLOW_CONFIG_MOBILE_NETWORKS)) {
            return;
        }
        mStarted = true;
        mGroup.setEnabled(true);
        mSa = addSwitch("renoir_sa", R.string.renoir_radio_standalone, 205);
        mNrCa = addSwitch("renoir_nr_ca", R.string.renoir_radio_aggregation, 206);
        mN28 = addSwitch("renoir_n28", R.string.renoir_radio_n28, 207);
        Intent intent = new Intent().setClassName(TUNNEL_PACKAGE,
                TUNNEL_PACKAGE + ".QcrilMsgTunnelService");
        try {
            mBound = mContext.bindService(intent, this, Context.BIND_AUTO_CREATE);
        } catch (SecurityException e) {
            Log.w(TAG, "Cannot bind QCRIL tunnel", e);
        }
        if (!mBound) {
            onServiceDisconnected(null);
        }
    }

    void stop() {
        mStarted = false;
        mTunnel = null;
        if (mBound) {
            mContext.unbindService(this);
            mBound = false;
        }
        if (mSa != null) {
            mGroup.removePreference(mSa);
        }
        if (mNrCa != null) {
            mGroup.removePreference(mNrCa);
        }
        if (mN28 != null) {
            mGroup.removePreference(mN28);
        }
    }

    private SwitchPreferenceCompat addSwitch(String key, int title, int order) {
        SwitchPreferenceCompat preference = new SwitchPreferenceCompat(mContext);
        preference.setKey(key + "_" + mSlot);
        preference.setIconSpaceReserved(false);
        preference.setTitle(title);
        preference.setOrder(order);
        preference.setPersistent(false);
        preference.setEnabled(false);
        preference.setSummary(R.string.renoir_radio_reading);
        preference.setOnPreferenceChangeListener((pref, value) -> {
            update(preference, (Boolean) value);
            return false;
        });
        mGroup.addPreference(preference);
        return preference;
    }

    @Override
    public void onServiceConnected(ComponentName name, IBinder service) {
        if (!mStarted) {
            return;
        }
        mTunnel = service;
        if (mSa != null) {
            update(mSa, null);
        }
        update(mNrCa, null);
        update(mN28, null);
    }

    @Override
    public void onServiceDisconnected(ComponentName name) {
        mTunnel = null;
        if (!mStarted) {
            return;
        }
        for (SwitchPreferenceCompat preference : new SwitchPreferenceCompat[]{mSa, mNrCa, mN28}) {
            if (preference != null) {
                preference.setEnabled(false);
                preference.setSummary(R.string.renoir_radio_unavailable);
            }
        }
    }

    @Override
    public void onNullBinding(ComponentName name) {
        onServiceDisconnected(name);
    }

    @Override
    public void onBindingDied(ComponentName name) {
        onServiceDisconnected(name);
    }

    private void update(SwitchPreferenceCompat preference, Boolean desired) {
        IBinder service = mTunnel;
        if (service == null) {
            return;
        }
        boolean standalone = preference == mSa;
        int feature = preference == mN28 ? N28_FEATURE : NR_CA_FEATURE;
        preference.setEnabled(false);
        preference.setSummary(desired == null ? R.string.renoir_radio_reading
                : R.string.renoir_radio_updating);
        MODEM.execute(() -> {
            if (desired != null) {
                try {
                    if (standalone) {
                        request(service, false, SA_NSA_SWITCH,
                                desired ? ALLOW_SA_AND_NSA : DISABLE_SA);
                    } else {
                        request(service, feature == NR_CA_FEATURE, MODEM_FEATURE_CONTROL,
                                feature, desired ? 1 : 0, mSlot);
                    }
                } catch (RemoteException | RuntimeException e) {
                    Log.w(TAG, "Modem update returned an error for slot " + mSlot, e);
                }
            }
            int result = readMode(service, standalone, feature, desired);
            boolean known = isKnownMode(standalone, result);
            boolean checked = isEnabled(standalone, result);
            boolean confirmed = desired == null || checked == desired;
            mMain.post(() -> {
                if (mTunnel != service) {
                    return;
                }
                preference.setChecked(known && checked);
                preference.setEnabled(known && (!standalone || result != DISABLE_NSA));
                if (!known) {
                    preference.setSummary(R.string.renoir_radio_unavailable);
                } else if (!confirmed) {
                    preference.setSummary(R.string.renoir_radio_failed);
                } else if (standalone && Boolean.TRUE.equals(desired)) {
                    preference.setSummary(R.string.renoir_radio_sa_reselect);
                } else {
                    preference.setSummary(null);
                }
            });
        });
    }

    private int readMode(IBinder service, boolean standalone, int feature, Boolean desired) {
        long deadline = SystemClock.elapsedRealtime() + CONFIRM_TIMEOUT_MS;
        int lastMode = -1;
        do {
            try {
                int mode = standalone ? request(service, true, SA_NSA_SWITCH, QUERY_SA)
                        : request(service, true, MODEM_FEATURE_CONTROL,
                                feature, QUERY_FEATURE, mSlot);
                if (isKnownMode(standalone, mode)) {
                    lastMode = mode;
                    if (desired == null || isEnabled(standalone, mode) == desired) {
                        return mode;
                    }
                }
            } catch (RemoteException | RuntimeException e) {
                Log.w(TAG, "Cannot read modem setting for slot " + mSlot, e);
            }
            long remaining = deadline - SystemClock.elapsedRealtime();
            if (desired == null || remaining <= 0) {
                break;
            }
            // The modem can acknowledge a write before a query reflects the new mode.
            SystemClock.sleep(Math.min(remaining, CONFIRM_INTERVAL_MS));
        } while (true);
        return lastMode;
    }

    private static boolean isKnownMode(boolean standalone, int mode) {
        return mode == 0 || mode == 1 || (standalone && mode == DISABLE_NSA);
    }

    private static boolean isEnabled(boolean standalone, int mode) {
        return standalone ? mode == ALLOW_SA_AND_NSA || mode == DISABLE_NSA : mode == 1;
    }

    // QcrilMsgTunnel.sendOemRilRequestRaw uses a QOEMHOOK header and native-order words.
    private int request(IBinder service, boolean readResponse, int command, int... words)
            throws RemoteException {
        byte[] header = "QOEMHOOK".getBytes(StandardCharsets.US_ASCII);
        int payloadSize = words.length * Integer.BYTES;
        ByteBuffer message = ByteBuffer.allocate(header.length + 2 * Integer.BYTES + payloadSize)
                .order(ByteOrder.LITTLE_ENDIAN);
        message.put(header).putInt(command).putInt(payloadSize);
        for (int word : words) {
            message.putInt(word);
        }

        Parcel input = Parcel.obtain();
        Parcel output = Parcel.obtain();
        try {
            input.writeInterfaceToken(TUNNEL_PACKAGE + ".IQcrilMsgTunnel");
            input.writeByteArray(message.array());
            input.writeInt(2048);
            // The band policy hook uses the primary RIL's EFS client.
            // The last payload word still identifies the target subscription.
            boolean bandPolicy = command == MODEM_FEATURE_CONTROL && words[0] == N28_FEATURE;
            input.writeInt(bandPolicy ? PRIMARY_RIL : mSlot);
            if (!service.transact(IBinder.FIRST_CALL_TRANSACTION, input, output, 0)) {
                throw new RemoteException("QCRIL request unavailable");
            }
            output.readException();
            int size = output.readInt();
            if (size < 0) {
                throw new RemoteException("QCRIL returned " + size);
            }
            if (!readResponse) {
                return size;
            }
            byte[] response = output.createByteArray();
            // The n28 query returns one byte, unlike the SA and NRCA queries.
            if (command == MODEM_FEATURE_CONTROL && words[0] == N28_FEATURE) {
                if (size != 1 || response == null || response.length == 0) {
                    throw new RemoteException("Invalid n28 response");
                }
                return Byte.toUnsignedInt(response[0]);
            }
            if (size < Integer.BYTES || response == null || response.length < Integer.BYTES) {
                throw new RemoteException("Incomplete QCRIL response");
            }
            return ByteBuffer.wrap(response).order(ByteOrder.LITTLE_ENDIAN).getInt();
        } finally {
            input.recycle();
            output.recycle();
        }
    }
}
