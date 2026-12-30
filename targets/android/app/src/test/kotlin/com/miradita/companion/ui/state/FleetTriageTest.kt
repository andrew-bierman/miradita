package com.miradita.companion.ui.state

import com.miradita.companion.contract.HostSnapshot
import com.miradita.companion.contract.SourceProvenance
import com.miradita.companion.contract.TimeSeriesPoint
import com.miradita.companion.contract.WidgetConfig
import com.miradita.companion.contract.WidgetSnapshot
import com.miradita.companion.contract.WidgetValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FleetTriageTest {

    private fun host(
        id: String,
        name: String,
        status: String = "up",
        cpu: Double? = 20.0,
        memory: Double? = 30.0,
        disk: Double? = 40.0,
        bytesPerSecond: Double? = null,
    ) = HostSnapshot(
        id = id,
        name = name,
        status = status,
        sampledAtMillis = 1_700_000_000_000L,
        cpu = cpu,
        memory = memory,
        disk = disk,
        bytesPerSecond = bytesPerSecond,
    )

    @Test
    fun `metricSeverity classifies thresholds and non-finite inputs`() {
        assertEquals(MetricSeverity.HEALTHY, FleetTriage.metricSeverity(0.0))
        assertEquals(MetricSeverity.HEALTHY, FleetTriage.metricSeverity(74.9))
        assertEquals(MetricSeverity.WARNING, FleetTriage.metricSeverity(75.0))
        assertEquals(MetricSeverity.WARNING, FleetTriage.metricSeverity(89.9))
        assertEquals(MetricSeverity.CRITICAL, FleetTriage.metricSeverity(90.0))
        assertEquals(MetricSeverity.UNKNOWN, FleetTriage.metricSeverity(null))
        assertEquals(MetricSeverity.UNKNOWN, FleetTriage.metricSeverity(Double.NaN))
        assertEquals(MetricSeverity.UNKNOWN, FleetTriage.metricSeverity(Double.POSITIVE_INFINITY))
    }

    @Test
    fun `summarize computes fleet KPIs in one pass and ignores non-finite values`() {
        val hosts = listOf(
            host("h1", "web-01", "up", cpu = 22.0, memory = 48.0),
            host("h2", "db-01", "up", cpu = 93.5, memory = 78.0),
            host("h3", "edge-01", "down", cpu = Double.NaN, memory = null),
            host("h4", "nas-01", "up", cpu = 18.0, memory = 85.0, disk = 82.0),
        )

        val summary = FleetTriage.summarize(hosts)
        assertEquals(4, summary.totalHosts)
        assertEquals(3, summary.upCount)
        assertEquals(1, summary.downCount)
        assertEquals(3, summary.attentionCount)
        assertEquals(93.5, summary.peakCpu!!, 0.001)
        assertEquals(85.0, summary.peakMemory!!, 0.001)
        assertEquals(FleetSummary.EMPTY, FleetTriage.summarize(emptyList()))
    }

    @Test
    fun `filterAndSort handles query, attention filter, and metric sorting with nulls last`() {
        val hosts = listOf(
            host("h1", "alpha-healthy", "up", cpu = 15.0, memory = 30.0, disk = 25.0),
            host("h2", "beta-hot-cpu", "up", cpu = 92.0, memory = 55.0, disk = 45.0),
            host("h3", "gamma-down", "down", cpu = null, memory = null, disk = 60.0),
            host("h4", "delta-warn-disk", "up", cpu = 40.0, memory = 35.0, disk = 84.0),
        )

        assertEquals(
            listOf("h2", "h3", "h4"),
            FleetTriage.filterAndSort(hosts, attentionOnly = true).map { it.id },
        )
        assertEquals(
            listOf("h3", "h2", "h4", "h1"),
            FleetTriage.filterAndSort(hosts, sortMode = HostSortMode.ATTENTION).map { it.id },
        )
        assertEquals(
            listOf("h2", "h4", "h1", "h3"),
            FleetTriage.filterAndSort(hosts, sortMode = HostSortMode.CPU).map { it.id },
        )
        assertEquals(
            listOf("h4", "h3", "h2", "h1"),
            FleetTriage.filterAndSort(hosts, sortMode = HostSortMode.DISK).map { it.id },
        )
        assertEquals(
            listOf("h2"),
            FleetTriage.filterAndSort(hosts, query = "HOT", attentionOnly = true).map { it.id },
        )
    }

    @Test
    fun `summarizeTimeSeries splits disconnected segments and skips non-finite values`() {
        val points = listOf(
            TimeSeriesPoint(1_000L, 10.0, segment = 0),
            TimeSeriesPoint(2_000L, 20.0, segment = 0),
            TimeSeriesPoint(3_000L, Double.NaN, segment = 0),
            TimeSeriesPoint(4_000L, 40.0, segment = 1),
            TimeSeriesPoint(5_000L, 50.0, segment = 1),
        )
        val summary = FleetTriage.summarizeTimeSeries(points)!!
        assertEquals(4, summary.sampleCount)
        assertEquals(2, summary.segments.size)
        assertEquals(10.0, summary.min, 0.001)
        assertEquals(50.0, summary.max, 0.001)
        assertEquals(30.0, summary.avg, 0.001)
        assertEquals(50.0, summary.latest, 0.001)

        assertNull(FleetTriage.summarizeTimeSeries(emptyList()))
        assertNull(FleetTriage.summarizeTimeSeries(listOf(TimeSeriesPoint(1_000L, Double.NaN))))
    }

    @Test
    fun `formatThroughput formats units cleanly and rejects invalid inputs`() {
        assertEquals("512 B/s", FleetTriage.formatThroughput(512.0))
        assertEquals("2.0 KB/s", FleetTriage.formatThroughput(2_048.0))
        assertEquals("1.5 MB/s", FleetTriage.formatThroughput(1_572_864.0))
        assertEquals("2.00 GB/s", FleetTriage.formatThroughput(2_147_483_648.0))
        assertNull(FleetTriage.formatThroughput(null))
        assertNull(FleetTriage.formatThroughput(-1.0))
        assertNull(FleetTriage.formatThroughput(Double.NaN))
    }

    @Test
    fun `DashboardViewModel updates fleetSummary and filters host metrics interactively`() {
        val now = 1_700_000_000_000L
        val vm = DashboardViewModel(clockMillis = { now })
        val mixedHosts = listOf(
            host("a", "quiet-node", "up", cpu = 12.0, memory = 20.0),
            host("b", "busy-node", "up", cpu = 91.0, memory = 60.0),
            host("c", "offline-node", "down", cpu = null, memory = null),
        )
        vm.applySnapshots(
            listOf(
                WidgetSnapshot(
                    config = WidgetConfig("computers", "Computers", WidgetConfig.Family.METRICS, "test", provenance = SourceProvenance.FIXTURE),
                    value = WidgetValue.Metrics(mixedHosts),
                    sampledAtMillis = now,
                ),
            ),
        )

        assertEquals(3, vm.uiState.value.fleetSummary.totalHosts)
        assertEquals(2, vm.uiState.value.fleetSummary.attentionCount)
        assertFalse(vm.uiState.value.hasActiveHostFilter)

        vm.toggleAttentionOnly()
        assertTrue(vm.uiState.value.hasActiveHostFilter)
        val filteredCard = vm.uiState.value.sections.first().cards.first { it.card.id == "computers" }
        val filteredHosts = (filteredCard.snapshot!!.resolvedValue as WidgetValue.Metrics).hosts
        assertEquals(listOf("b", "c"), filteredHosts.map { it.id })
        // Fleet summary always reflects the full unfiltered fleet.
        assertEquals(3, vm.uiState.value.fleetSummary.totalHosts)

        vm.cycleHostSortMode()
        assertEquals(HostSortMode.ATTENTION, vm.uiState.value.hostSortMode)
        val sortedHosts = (vm.uiState.value.sections.first().cards.first { it.card.id == "computers" }.snapshot!!.resolvedValue as WidgetValue.Metrics).hosts
        assertEquals(listOf("c", "b"), sortedHosts.map { it.id })

        vm.setHostSearchQuery("busy")
        val searchedHosts = (vm.uiState.value.sections.first().cards.first { it.card.id == "computers" }.snapshot!!.resolvedValue as WidgetValue.Metrics).hosts
        assertEquals(listOf("b"), searchedHosts.map { it.id })

        vm.clearHostFilters()
        assertFalse(vm.uiState.value.hasActiveHostFilter)
        val restoredHosts = (vm.uiState.value.sections.first().cards.first { it.card.id == "computers" }.snapshot!!.resolvedValue as WidgetValue.Metrics).hosts
        assertEquals(3, restoredHosts.size)
    }
}
