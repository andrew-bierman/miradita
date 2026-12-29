package com.miradita.companion.contract

import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetContractTest {

    @Test
    fun `StatisticValue distinguishes zero, false, text, and null missing`() {
        val raw = """
            [
              { "id": "zero", "label": "Zero", "value": 0, "unit": "jobs" },
              { "id": "missing", "label": "Missing", "value": null, "unit": "jobs" },
              { "id": "flag", "label": "Active", "value": false, "unit": "" },
              { "id": "mode", "label": "Mode", "value": "idle", "unit": "" }
            ]
        """.trimIndent()

        val decoded = Json.decodeFromString(ListSerializer(Statistic.serializer()), raw)
        assertEquals(StatisticValue.Number(0.0), decoded[0].value)
        assertEquals("0", decoded[0].value.displayText)

        assertEquals(StatisticValue.Missing, decoded[1].value)
        assertEquals("Unavailable", decoded[1].value.displayText)

        assertEquals(StatisticValue.BooleanValue(false), decoded[2].value)
        assertEquals("No", decoded[2].value.displayText)

        assertEquals(StatisticValue.Text("idle"), decoded[3].value)
        assertEquals("idle", decoded[3].value.displayText)
    }

    @Test
    fun `WidgetSnapshot staleness and failure sample retention`() {
        val now = 1_700_000_000_000L
        val config = WidgetConfig(
            id = "queue",
            title = "Queue",
            family = WidgetConfig.Family.STATISTICS,
            source = "homarr:queue",
            staleAfterMillis = 180_000L,
        )
        val fresh = WidgetSnapshot(
            config = config,
            value = WidgetValue.Statistics(listOf(Statistic("p", "Pending", StatisticValue.Number(3.0)))),
            sampledAtMillis = now - 60_000L,
        )
        assertFalse(fresh.isStale(now))
        assertTrue(fresh.isStale(now + 120_000L))
        assertTrue(fresh.copy(sampledAtMillis = null).isStale(now))
        assertTrue(fresh.copy(sourceIsStale = true).isStale(now))

        val failed = fresh.failing(WidgetIssue.UNAVAILABLE, receivedAtMillis = now)
        assertEquals(WidgetIssue.UNAVAILABLE, failed.resolvedIssue)
        assertEquals(fresh.sampledAtMillis, failed.sampledAtMillis)
        assertEquals(fresh.value, failed.resolvedValue)
        assertEquals(now, failed.failedResponse?.receivedAtMillis)
    }

    @Test
    fun `GaugeItem clamps fraction and rejects invalid ranges`() {
        val clampedHigh = GaugeItem("disk", "Disk", 120.0, "%", 0.0, 100.0)
        assertEquals(1.0, clampedHigh.fraction!!, 0.0001)

        val clampedLow = GaugeItem("temp", "Temp", -5.0, "C", 0.0, 100.0)
        assertEquals(0.0, clampedLow.fraction!!, 0.0001)

        val invalidRange = GaugeItem("bad", "Bad", 50.0, "%", 100.0, 100.0)
        assertNull(invalidRange.fraction)

        val nanGauge = GaugeItem("nan", "NaN", Double.NaN, "%", 0.0, 100.0)
        assertNull(nanGauge.finiteValue)
        assertNull(nanGauge.fraction)
    }

    @Test
    fun `mismatched WidgetValue family resolves to unsupported`() {
        val snapshot = WidgetSnapshot(
            config = WidgetConfig("w1", "Health", WidgetConfig.Family.HEALTH, "demo"),
            value = WidgetValue.Statistics(emptyList()),
            sampledAtMillis = 1000L,
        )
        assertEquals(WidgetIssue.UNSUPPORTED, snapshot.resolvedIssue)
        assertTrue(snapshot.resolvedValue is WidgetValue.Unsupported)
    }
}
