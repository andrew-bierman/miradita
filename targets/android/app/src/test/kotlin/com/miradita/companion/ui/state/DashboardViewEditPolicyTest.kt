package com.miradita.companion.ui.state

import com.miradita.companion.contract.DashboardConfiguration
import com.miradita.companion.contract.VisualDensity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DashboardViewEditPolicyTest {

    @Test
    fun `idle View hides toolbar and prevents idle sleep without exposing Settings controls`() {
        val policy = DashboardViewEditPolicy(mode = DashboardViewMode.VIEW)
        assertTrue(policy.isConfiguredIdleView)
        assertFalse(policy.showsNavigationToolbar)
        assertTrue(policy.showsPassiveSurface)
        assertTrue(policy.preventsIdleSleep)
        assertFalse(policy.cardsInteractive)
        assertFalse(policy.showsConfigurationNotices)
        assertTrue(policy.settingsOwnedControlsExposedInDashboard.isEmpty())
    }

    @Test
    fun `Edit mode shows toolbar, layout controls, and notices`() {
        val policy = DashboardViewEditPolicy(mode = DashboardViewMode.EDIT)
        assertFalse(policy.isConfiguredIdleView)
        assertTrue(policy.showsNavigationToolbar)
        assertFalse(policy.showsPassiveSurface)
        assertFalse(policy.preventsIdleSleep)
        assertTrue(policy.cardsInteractive)
        assertTrue(policy.exposesLayoutControls)
        assertTrue(policy.exposesDoneAction)
        assertTrue(policy.showsConfigurationNotices)
    }

    @Test
    fun `DashboardViewModel maps showcase fixtures and toggles mode`() {
        val vm = DashboardViewModel(clockMillis = { 1_700_000_000_000L })
        val initial = vm.uiState.value
        assertEquals(DashboardConfiguration.SHOWCASE.title, initial.configuration.title)
        assertEquals(DashboardViewMode.VIEW, initial.policy.mode)
        assertEquals(1, initial.sections.size)
        assertEquals(4, initial.sections[0].cards.size)

        vm.toggleEditMode()
        assertEquals(DashboardViewMode.EDIT, vm.uiState.value.policy.mode)

        vm.setColumns(3)
        vm.setVisualDensity(VisualDensity.COMPACT)
        assertEquals(3, vm.uiState.value.configuration.columns)
        assertEquals(VisualDensity.COMPACT, vm.uiState.value.configuration.resolvedVisualDensity)

        vm.exitEditMode()
        assertEquals(DashboardViewMode.VIEW, vm.uiState.value.policy.mode)
    }
}
