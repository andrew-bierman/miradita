package com.miradita.companion.contract

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class DashboardConfigurationTest {

    @Test
    fun `decodes bounded configuration fixture with sections and hostChart`() {
        val raw = """
            {
              "version": 1,
              "title": "Homelab",
              "columns": 3,
              "visualDensity": "comfortable",
              "appearance": { "background": "midnight", "accent": "teal" },
              "screenPaging": true,
              "cards": [
                {
                  "id": "cpu-chart",
                  "type": "hostChart",
                  "title": "CPU",
                  "binding": { "source": "beszel", "hostId": "node-1" },
                  "chart": { "seriesID": "cpu", "style": "area" },
                  "size": "medium",
                  "density": "detailed"
                },
                {
                  "id": "queue-stats",
                  "type": "statistics",
                  "binding": {
                    "source": "homarr:queue",
                    "fieldKeys": ["pending", "missing_key"],
                    "fieldLabels": { "pending": "Queued" }
                  },
                  "compact": true
                }
              ],
              "sections": [
                {
                  "id": "sec-1",
                  "title": "Compute",
                  "cardIDs": ["cpu-chart", "queue-stats"],
                  "sourcePath": { "components": [{ "key": "boards" }, { "index": 0 }] }
                }
              ]
            }
        """.trimIndent()

        val decoded = DashboardConfiguration.decode(raw)
        assertEquals("Homelab", decoded.title)
        assertEquals(3, decoded.columns)
        assertEquals(VisualDensity.COMFORTABLE, decoded.resolvedVisualDensity)
        assertEquals(DashboardAppearance.Background.MIDNIGHT, decoded.resolvedAppearance.background)
        assertEquals(DashboardAppearance.Accent.TEAL, decoded.resolvedAppearance.accent)
        assertTrue(decoded.usesScreenPaging)
        assertEquals(2, decoded.cards.size)
        assertEquals(Density.DETAILED, decoded.cards[0].presentationDensity)
        assertEquals(Density.COMPACT, decoded.cards[1].presentationDensity)
        assertEquals(WidgetGridSpan(columns = 2, rows = 1), decoded.cards[0].size?.span(3))
        assertEquals(1, decoded.orderedSections.size)
    }

    @Test
    fun `selectStatistics distinguishes zero from missing`() {
        val card = DashboardConfiguration.Card(
            id = "stats",
            type = "statistics",
            binding = DashboardConfiguration.Binding(
                source = "demo",
                fieldKeys = listOf("zero_val", "absent_val"),
                fieldLabels = mapOf("zero_val" to "Zero items"),
            ),
        )
        val input = listOf(
            Statistic(id = "zero_val", label = "Zero", value = StatisticValue.Number(0.0), unit = "jobs"),
        )
        val selected = card.selectStatistics(input)
        assertEquals(2, selected.size)
        assertEquals("Zero items", selected[0].label)
        assertEquals(StatisticValue.Number(0.0), selected[0].value)
        assertEquals("0", selected[0].value.displayText)
        assertEquals(StatisticValue.Missing, selected[1].value)
        assertEquals("Unavailable", selected[1].value.displayText)
    }

    @Test
    fun `rejects oversized payload without importEvidence`() {
        val hugeNotice = "a".repeat(DashboardConfiguration.MAXIMUM_BYTES + 100)
        val oversized = """
            {
              "version": 1,
              "title": "Big",
              "columns": 2,
              "cards": [
                {
                  "id": "c1",
                  "type": "hosts",
                  "binding": { "source": "beszel" },
                  "notice": "$hugeNotice"
                }
              ]
            }
        """.trimIndent()

        assertThrows(ConfigurationException.TooLarge::class.java) {
            DashboardConfiguration.decode(oversized)
        }
    }

    @Test
    fun `rejects invalid columns and hostChart without hostId`() {
        val badColumns = DashboardConfiguration.STANDARD.copy(columns = 5)
        assertThrows(ConfigurationException.Invalid::class.java) {
            badColumns.validated()
        }

        val badChart = DashboardConfiguration(
            title = "Bad Chart",
            cards = listOf(
                DashboardConfiguration.Card(
                    id = "c1",
                    type = "hostChart",
                    binding = DashboardConfiguration.Binding(source = "beszel", hostId = null),
                    chart = HostChartSelection(seriesID = "cpu"),
                ),
            ),
        )
        assertThrows(ConfigurationException.Invalid::class.java) {
            badChart.validated()
        }
    }
}
