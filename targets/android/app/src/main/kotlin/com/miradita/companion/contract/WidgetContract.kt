package com.miradita.companion.contract

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.buildClassSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import java.text.DecimalFormat
import kotlin.math.abs

@Serializable
enum class SourceProvenance {
    @SerialName("live")
    LIVE,

    @SerialName("fixture")
    FIXTURE,
}

data class WidgetConfig(
    val id: String,
    val title: String,
    val family: Family,
    val source: String,
    val staleAfterMillis: Long = 180_000L,
    val provenance: SourceProvenance = SourceProvenance.LIVE,
) {
    enum class Family {
        METRICS,
        STATISTICS,
        LIST,
        HEALTH,
        GAUGES,
        TIME_SERIES,
        UNSUPPORTED,
    }

    val clampedStaleAfterMillis: Long = maxOf(0L, staleAfterMillis)
}

@Serializable(with = StatisticValueSerializer::class)
sealed interface StatisticValue {
    data class Number(val value: Double) : StatisticValue
    data class Text(val value: String) : StatisticValue
    data class BooleanValue(val value: Boolean) : StatisticValue
    data object Missing : StatisticValue

    val displayText: String
        get() = when (this) {
            is Number -> formatNumber(value)
            is Text -> value
            is BooleanValue -> if (value) "Yes" else "No"
            Missing -> "Unavailable"
        }

    companion object {
        private fun formatNumber(value: Double): String {
            if (!value.isFinite()) return "Unavailable"
            val normalized = if (abs(value) == 0.0) 0.0 else value
            return DecimalFormat("#,##0.#").format(normalized)
        }
    }
}

object StatisticValueSerializer : KSerializer<StatisticValue> {
    override val descriptor: SerialDescriptor = buildClassSerialDescriptor("StatisticValue")

    override fun deserialize(decoder: Decoder): StatisticValue {
        val jsonDecoder = decoder as? JsonDecoder
            ?: throw SerializationException("StatisticValue requires JSON decoding.")
        val element = jsonDecoder.decodeJsonElement()
        if (element is JsonNull) return StatisticValue.Missing
        val primitive = element as? JsonPrimitive
            ?: throw SerializationException("StatisticValue must be a JSON primitive or null.")
        if (primitive.isString) return StatisticValue.Text(primitive.content)
        primitive.booleanOrNull?.let { return StatisticValue.BooleanValue(it) }
        primitive.doubleOrNull?.let {
            return if (it.isFinite()) StatisticValue.Number(it) else StatisticValue.Missing
        }
        throw SerializationException("Unsupported StatisticValue primitive: $primitive")
    }

    override fun serialize(encoder: Encoder, value: StatisticValue) {
        val jsonEncoder = encoder as? JsonEncoder
            ?: throw SerializationException("StatisticValue requires JSON encoding.")
        val element = when (value) {
            is StatisticValue.Number -> JsonPrimitive(value.value)
            is StatisticValue.Text -> JsonPrimitive(value.value)
            is StatisticValue.BooleanValue -> JsonPrimitive(value.value)
            StatisticValue.Missing -> JsonNull
        }
        jsonEncoder.encodeJsonElement(element)
    }
}

@Serializable
data class Statistic(
    val id: String,
    val label: String,
    val value: StatisticValue,
    val unit: String = "",
)

@Serializable
data class StatusItem(
    val id: String,
    val title: String,
    val detail: String,
    val state: String,
)

@Serializable
enum class HealthState {
    @SerialName("healthy")
    HEALTHY,

    @SerialName("warning")
    WARNING,

    @SerialName("critical")
    CRITICAL,

    @SerialName("unknown")
    UNKNOWN,
}

@Serializable
data class HealthItem(
    val id: String,
    val title: String,
    val detail: String,
    val state: HealthState,
)

@Serializable
data class GaugeRange(
    val minimum: Double,
    val maximum: Double,
) {
    val isValid: Boolean
        get() = minimum.isFinite() && maximum.isFinite() && maximum > minimum && (maximum - minimum).isFinite()
}

data class GaugeItem(
    val id: String,
    val title: String,
    val value: Double?,
    val unit: String,
    val minimum: Double,
    val maximum: Double,
) {
    val finiteValue: Double? = value?.takeIf { it.isFinite() }

    val fraction: Double?
        get() {
            val v = finiteValue ?: return null
            if (!GaugeRange(minimum, maximum).isValid) return null
            if (v <= minimum) return 0.0
            if (v >= maximum) return 1.0
            return (v - minimum) / (maximum - minimum)
        }
}

enum class HostState(val title: String) {
    UP("Up"),
    DOWN("Down"),
    PAUSED("Paused"),
    PENDING("Pending"),
    UNKNOWN("Unknown"),
    ;

    companion object {
        fun fromStatus(status: String): HostState = when (status.lowercase()) {
            "up" -> UP
            "down" -> DOWN
            "paused" -> PAUSED
            "pending" -> PENDING
            else -> UNKNOWN
        }
    }
}

data class MetricPoint(
    val timestampMillis: Long,
    val cpu: Double?,
    val memory: Double?,
)

data class HostSnapshot(
    val id: String,
    val name: String,
    val status: String,
    val sampledAtMillis: Long?,
    val cpu: Double?,
    val memory: Double?,
    val disk: Double?,
    val bytesPerSecond: Double?,
    val history: List<MetricPoint> = emptyList(),
) {
    val state: HostState get() = HostState.fromStatus(status)

    fun isStale(nowMillis: Long): Boolean {
        val sampled = sampledAtMillis ?: return true
        return nowMillis - sampled > 180_000L
    }
}

data class TimeSeriesPoint(
    val timestampMillis: Long,
    val value: Double,
    val segment: Int = 0,
)

data class TimeSeriesItem(
    val id: String,
    val title: String,
    val unit: String,
    val points: List<TimeSeriesPoint>,
)

sealed interface WidgetValue {
    val family: WidgetConfig.Family

    data class Metrics(val hosts: List<HostSnapshot>) : WidgetValue {
        override val family: WidgetConfig.Family = WidgetConfig.Family.METRICS
    }

    data class Statistics(val items: List<Statistic>) : WidgetValue {
        override val family: WidgetConfig.Family = WidgetConfig.Family.STATISTICS
    }

    data class StatusList(val items: List<StatusItem>) : WidgetValue {
        override val family: WidgetConfig.Family = WidgetConfig.Family.LIST
    }

    data class Health(val items: List<HealthItem>) : WidgetValue {
        override val family: WidgetConfig.Family = WidgetConfig.Family.HEALTH
    }

    data class Gauges(val items: List<GaugeItem>) : WidgetValue {
        override val family: WidgetConfig.Family = WidgetConfig.Family.GAUGES
    }

    data class TimeSeries(val items: List<TimeSeriesItem>) : WidgetValue {
        override val family: WidgetConfig.Family = WidgetConfig.Family.TIME_SERIES
    }

    data class Unsupported(val reason: String) : WidgetValue {
        override val family: WidgetConfig.Family = WidgetConfig.Family.UNSUPPORTED
    }
}

@Serializable
enum class WidgetIssue {
    @SerialName("unavailable")
    UNAVAILABLE,

    @SerialName("authentication")
    AUTHENTICATION,

    @SerialName("unsupported")
    UNSUPPORTED,
}

data class WidgetFailedResponse(
    val issue: WidgetIssue,
    val reason: String?,
    val receivedAtMillis: Long,
    val source: String,
)

enum class FailureValuePolicy {
    PRESERVE_PROVIDED,
    RETAIN_LAST_SUCCESSFUL,
}

data class WidgetSnapshot(
    val config: WidgetConfig,
    val value: WidgetValue,
    val sampledAtMillis: Long?,
    val issue: WidgetIssue? = null,
    val sourceIsStale: Boolean = false,
    val failedResponse: WidgetFailedResponse? = null,
    val failureValuePolicy: FailureValuePolicy = FailureValuePolicy.PRESERVE_PROVIDED,
    val fieldNotices: Map<String, String> = emptyMap(),
) {
    val id: String get() = config.id

    val resolvedValue: WidgetValue =
        if (value.family != config.family) {
            WidgetValue.Unsupported("Unsupported value for ${config.title}")
        } else {
            value
        }

    val resolvedIssue: WidgetIssue? =
        if (value.family != config.family) WidgetIssue.UNSUPPORTED else issue

    fun isStale(nowMillis: Long): Boolean {
        if (sourceIsStale) return true
        val sampled = sampledAtMillis ?: return true
        val ageMillis = nowMillis - sampled
        return ageMillis < -60_000L || ageMillis >= config.clampedStaleAfterMillis
    }

    fun failing(issue: WidgetIssue, receivedAtMillis: Long): WidgetSnapshot {
        val nextFailed = if (sampledAtMillis == null) {
            failedResponse
        } else {
            WidgetFailedResponse(
                issue = issue,
                reason = null,
                receivedAtMillis = receivedAtMillis,
                source = config.source,
            )
        }
        return copy(issue = issue, failedResponse = nextFailed)
    }

    fun retainingSample(after: WidgetSnapshot, receivedAtMillis: Long): WidgetSnapshot {
        val nextIssue = after.resolvedIssue ?: return after
        val reason = (after.resolvedValue as? WidgetValue.Unsupported)?.reason
        return copy(
            issue = nextIssue,
            failedResponse = WidgetFailedResponse(
                issue = nextIssue,
                reason = reason,
                receivedAtMillis = receivedAtMillis,
                source = after.config.source,
            ),
        )
    }

    fun refreshed(value: WidgetValue, sampledAtMillis: Long): WidgetSnapshot =
        WidgetSnapshot(config = config, value = value, sampledAtMillis = sampledAtMillis)
}

object WidgetFixtures {
    fun healthySamples(nowMillis: Long): List<WidgetSnapshot> {
        fun sample(id: String, title: String, value: WidgetValue): WidgetSnapshot =
            WidgetSnapshot(
                config = WidgetConfig(
                    id = id,
                    title = title,
                    family = value.family,
                    source = "Synthetic examples - not actual services or agent tasks",
                    provenance = SourceProvenance.FIXTURE,
                ),
                value = value,
                sampledAtMillis = nowMillis,
            )

        val host = HostSnapshot(
            id = "example-host",
            name = "homelab-node-01",
            status = "up",
            sampledAtMillis = nowMillis,
            cpu = 24.0,
            memory = 48.0,
            disk = 32.0,
            bytesPerSecond = 1_048_576.0,
            history = listOf(
                MetricPoint(nowMillis - 120_000L, cpu = 18.0, memory = 47.0),
                MetricPoint(nowMillis - 60_000L, cpu = 21.0, memory = 47.5),
                MetricPoint(nowMillis, cpu = 24.0, memory = 48.0),
            ),
        )

        return listOf(
            sample("computers", "Computers", WidgetValue.Metrics(listOf(host))),
            sample(
                "demo-queue",
                "Queue statistics",
                WidgetValue.Statistics(
                    listOf(
                        Statistic("pending", "Pending", StatisticValue.Number(0.0), "jobs"),
                        Statistic("completed", "Completed", StatisticValue.Number(248.0), "jobs"),
                        Statistic("backlog", "Backlog", StatisticValue.Missing, "jobs"),
                    ),
                ),
            ),
            sample(
                "demo-health",
                "Service health",
                WidgetValue.Health(
                    listOf(
                        HealthItem("gateway", "Example gateway", "Synthetic successful check", HealthState.HEALTHY),
                        HealthItem("storage", "Example storage", "Synthetic successful check", HealthState.HEALTHY),
                    ),
                ),
            ),
            sample(
                "demo-capacity",
                "Capacity",
                WidgetValue.Gauges(
                    listOf(
                        GaugeItem("disk", "Example disk usage", 42.0, "%", 0.0, 100.0),
                        GaugeItem("memory", "Example memory usage", 63.0, "%", 0.0, 100.0),
                    ),
                ),
            ),
            sample(
                "demo-workers",
                "Workers",
                WidgetValue.StatusList(
                    listOf(
                        StatusItem("worker-a", "Example worker A", "Synthetic processing status", "Processing"),
                        StatusItem("worker-b", "Example worker B", "Synthetic ready status", "Ready"),
                    ),
                ),
            ),
            sample(
                "demo-series",
                "Synthetic history",
                WidgetValue.TimeSeries(
                    listOf(
                        TimeSeriesItem(
                            id = "throughput",
                            title = "Example throughput",
                            unit = "jobs/min",
                            points = listOf(8.0, 12.0, 10.0, 18.0, 16.0, 24.0).mapIndexed { idx, v ->
                                TimeSeriesPoint(nowMillis + (idx - 5) * 60_000L, v)
                            },
                        ),
                    ),
                ),
            ),
        )
    }
}
