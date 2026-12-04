// SPDX-License-Identifier: Apache-2.0

package com.xiaomi.renoir.radio;

import android.os.Bundle;

import androidx.preference.PreferenceCategory;
import androidx.preference.PreferenceScreen;

import com.android.settingslib.collapsingtoolbar.CollapsingToolbarBaseActivity;
import com.android.settingslib.widget.SettingsBasePreferenceFragment;

public final class RadioSettingsActivity extends CollapsingToolbarBaseActivity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        setTitle(R.string.title);
        if (state == null) {
            getSupportFragmentManager().beginTransaction()
                    .replace(com.android.settingslib.collapsingtoolbar.R.id.content_frame,
                            new RadioFragment())
                    .commit();
        }
    }

    public static final class RadioFragment extends SettingsBasePreferenceFragment {
        private RenoirRadioPreferences mSlot1;
        private RenoirRadioPreferences mSlot2;

        @Override
        public void onCreatePreferences(Bundle state, String rootKey) {
            PreferenceScreen screen = getPreferenceManager().createPreferenceScreen(requireContext());
            setPreferenceScreen(screen);
            mSlot1 = new RenoirRadioPreferences(addSlot(screen, R.string.slot1), 0);
            mSlot2 = new RenoirRadioPreferences(addSlot(screen, R.string.slot2), 1);
        }

        private PreferenceCategory addSlot(PreferenceScreen screen, int title) {
            PreferenceCategory category = new PreferenceCategory(screen.getContext());
            category.setTitle(title);
            screen.addPreference(category);
            return category;
        }

        @Override
        public void onStart() {
            super.onStart();
            mSlot1.start();
            mSlot2.start();
        }

        @Override
        public void onStop() {
            mSlot1.stop();
            mSlot2.stop();
            super.onStop();
        }
    }
}
