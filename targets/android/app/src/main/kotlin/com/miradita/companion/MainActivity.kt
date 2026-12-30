package com.miradita.companion

import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.miradita.companion.ui.mobile.DashboardScreen
import com.miradita.companion.ui.state.DashboardViewModel
import com.miradita.companion.ui.theme.MiraditaTheme
import com.miradita.companion.ui.tv.TvDashboardScreen

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val isTv = isTelevisionDevice()

        setContent {
            val vm: DashboardViewModel = viewModel()
            val uiState by vm.uiState.collectAsStateWithLifecycle()

            LaunchedEffect(uiState.policy.preventsIdleSleep) {
                if (uiState.policy.preventsIdleSleep) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
            }

            MiraditaTheme(appearance = uiState.configuration.resolvedAppearance) {
                if (isTv) {
                    TvDashboardScreen(
                        state = uiState,
                        onToggleEdit = vm::toggleEditMode,
                        onDoneEdit = vm::exitEditMode,
                        onOpenSettings = vm::openSettings,
                        onCloseSettings = vm::closeSettings,
                        onSetColumns = vm::setColumns,
                        onSetVisualDensity = vm::setVisualDensity,
                        onToggleAttentionOnly = vm::toggleAttentionOnly,
                        onCycleHostSortMode = vm::cycleHostSortMode,
                    )
                } else {
                    DashboardScreen(
                        state = uiState,
                        onToggleEdit = vm::toggleEditMode,
                        onDoneEdit = vm::exitEditMode,
                        onOpenSettings = vm::openSettings,
                        onCloseSettings = vm::closeSettings,
                        onSetColumns = vm::setColumns,
                        onSetVisualDensity = vm::setVisualDensity,
                        onSetAppearance = vm::setAppearance,
                        onToggleAttentionOnly = vm::toggleAttentionOnly,
                        onCycleHostSortMode = vm::cycleHostSortMode,
                        onClearHostFilters = vm::clearHostFilters,
                    )
                }
            }
        }
    }

    private fun isTelevisionDevice(): Boolean {
        val uiModeManager = getSystemService(UI_MODE_SERVICE) as? UiModeManager
        if (uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) {
            return true
        }
        return packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }
}
