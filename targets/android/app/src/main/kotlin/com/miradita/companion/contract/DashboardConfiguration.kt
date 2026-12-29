package com.miradita.companion.contract

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.buildClassSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

sealed class ConfigurationException(message: String) : IllegalArgumentException(message) {
    class Invalid(message: String = "Invalid configuration. Use version 1, 1-4 columns, and at most 32 cards with unique IDs.") :
        ConfigurationException(message)

    class TooLarge(message: String = "Configuration exceeds its supported size limit.") :
        ConfigurationException(message)
}

@Serializable
enum class Density {
    @SerialName("compact")
    COMPACT,

    @SerialName("standard")
    STANDARD,

    @SerialName("detailed")
    DETAILED,
}

@Serializable
enum class VisualDensity(val title: String) {
    @SerialName("compact")
    COMPACT("Compact"),

    @SerialName("standard")
    STANDARD("Default"),

    @SerialName("comfortable")
    COMFORTABLE("Comfortable"),
}

@Serializable
enum class WidgetSize {
    @SerialName("small")
    SMALL,

    @SerialName("medium")
    MEDIUM,

    @SerialName("large")
    LARGE,
    ;

    fun span(inColumns: Int): WidgetGridSpan {
        val wide = minOf(2, maxOf(1, inColumns))
        return when (this) {
            SMALL -> WidgetGridSpan(columns = 1, rows = 1)
            MEDIUM -> WidgetGridSpan(columns = wide, rows = 1)
            LARGE -> WidgetGridSpan(columns = wide, rows = wide)
        }
    }
}

data class WidgetGridSpan(
    val columns: Int,
    val rows: Int,
)

@Serializable
data class DashboardAppearance(
    val background: Background = Background.SYSTEM,
    val accent: Accent = Accent.SYSTEM,
) {
    @Serializable
    enum class Background(val title: String) {
        @SerialName("system")
        SYSTEM("System"),

        @SerialName("midnight")
        MIDNIGHT("Midnight"),

        @SerialName("slate")
        SLATE("Slate"),
    }

    @Serializable
    enum class Accent(val title: String) {
        @SerialName("system")
        SYSTEM("System"),

        @SerialName("blue")
        BLUE("Blue"),

        @SerialName("teal")
        TEAL("Teal"),

        @SerialName("purple")
        PURPLE("Purple"),
    }

    companion object {
        val STANDARD = DashboardAppearance()
    }
}

@Serializable
data class HostChartSelection(
    val seriesID: String,
    val style: Style = Style.LINE,
) {
    @Serializable
    enum class Style {
        @SerialName("line")
        LINE,

        @SerialName("area")
        AREA,

        @SerialName("bar")
        BAR,
    }
}

@Serializable(with = SourceFieldPathSerializer::class)
data class SourceFieldPath(
    val components: List<Component>,
) {
    sealed interface Component {
        data class Key(val key: String) : Component
        data class Index(val index: Int) : Component
    }

    init {
        require(components.size <= 32) { "SourceFieldPath cannot exceed 32 components." }
        var keyBytes = 0
        for (component in components) {
            when (component) {
                is Component.Key -> {
                    val bytes = component.key.toByteArray(Charsets.UTF_8).size
                    require(bytes <= DashboardConfiguration.MAXIMUM_BYTES - keyBytes) {
                        "SourceFieldPath exceeds byte limit."
                    }
                    keyBytes += bytes
                }
                is Component.Index -> {
                    require(component.index >= 0) { "SourceFieldPath index must be non-negative." }
                }
            }
        }
    }
}

object SourceFieldPathSerializer : KSerializer<SourceFieldPath> {
    override val descriptor: SerialDescriptor = buildClassSerialDescriptor("SourceFieldPath")

    override fun deserialize(decoder: Decoder): SourceFieldPath {
        val jsonDecoder = decoder as? JsonDecoder
            ?: throw SerializationException("SourceFieldPath requires JSON decoding.")
        val obj = jsonDecoder.decodeJsonElement().jsonObject
        if (obj.keys != setOf("components")) {
            throw SerializationException("SourceFieldPath must contain only 'components'.")
        }
        val array = obj["components"] as? kotlinx.serialization.json.JsonArray
            ?: throw SerializationException("'components' must be an array.")
        val components = array.map { item ->
            val entry = item.jsonObject
            if (entry.size != 1) {
                throw SerializationException("SourceFieldPath component must have exactly one key.")
            }
            when {
                entry.containsKey("key") -> {
                    val prim = entry["key"]?.jsonPrimitive
                        ?: throw SerializationException("Invalid key component.")
                    if (!prim.isString) throw SerializationException("Key component must be a string.")
                    SourceFieldPath.Component.Key(prim.content)
                }
                entry.containsKey("index") -> {
                    val idx = entry["index"]?.jsonPrimitive?.intOrNull
                        ?: throw SerializationException("Index component must be an integer.")
                    if (idx < 0) throw SerializationException("Index must be non-negative.")
                    SourceFieldPath.Component.Index(idx)
                }
                else -> throw SerializationException("Unknown SourceFieldPath component.")
            }
        }
        return try {
            SourceFieldPath(components)
        } catch (e: IllegalArgumentException) {
            throw SerializationException(e.message ?: "Invalid SourceFieldPath", e)
        }
    }

    override fun serialize(encoder: Encoder, value: SourceFieldPath) {
        val jsonEncoder = encoder as? JsonEncoder
            ?: throw SerializationException("SourceFieldPath requires JSON encoding.")
        val array = kotlinx.serialization.json.JsonArray(
            value.components.map { component ->
                when (component) {
                    is SourceFieldPath.Component.Key -> buildJsonObject {
                        put("key", JsonPrimitive(component.key))
                    }
                    is SourceFieldPath.Component.Index -> buildJsonObject {
                        put("index", JsonPrimitive(component.index))
                    }
                }
            },
        )
        jsonEncoder.encodeJsonElement(JsonObject(mapOf("components" to array)))
    }
}

@Serializable
data class DashboardConfiguration(
    val version: Int = 1,
    val title: String,
    val columns: Int = 2,
    val visualDensity: VisualDensity? = null,
    val appearance: DashboardAppearance? = null,
    val screenPaging: Boolean? = null,
    val cards: List<Card>,
    val sections: List<Section>? = null,
    val importEvidence: JsonElement? = null,
) {
    @Serializable
    data class Section(
        val id: String,
        val title: String,
        val cardIDs: List<String>,
        val sourcePath: SourceFieldPath? = null,
    )

    @Serializable
    data class Binding(
        val source: String,
        val hostId: String? = null,
        val fieldKeys: List<String>? = null,
        val fieldLabels: Map<String, String>? = null,
    )

    @Serializable
    data class Card(
        val id: String,
        val type: String,
        val title: String? = null,
        val binding: Binding,
        val chart: HostChartSelection? = null,
        val size: WidgetSize? = null,
        val compact: Boolean? = null,
        val density: Density? = null,
        val capability: String? = null,
        val notice: String? = null,
    ) {
        val presentationDensity: Density
            get() = density ?: if (compact == true) Density.COMPACT else Density.STANDARD

        fun selectStatistics(statistics: List<Statistic>): List<Statistic> {
            val keys = binding.fieldKeys ?: statistics.map { it.id }
            return keys.map { key ->
                val statistic = statistics.firstOrNull { it.id == key }
                Statistic(
                    id = key,
                    label = binding.fieldLabels?.get(key) ?: statistic?.label ?: key,
                    value = statistic?.value ?: StatisticValue.Missing,
                    unit = statistic?.unit ?: "",
                )
            }
        }
    }

    val resolvedAppearance: DashboardAppearance
        get() = appearance ?: DashboardAppearance.STANDARD

    val usesScreenPaging: Boolean
        get() = screenPaging ?: false

    val resolvedVisualDensity: VisualDensity
        get() = visualDensity ?: VisualDensity.STANDARD

    val orderedSections: List<Section>
        get() = sections ?: listOf(
            Section(id = "dashboard", title = title, cardIDs = cards.map { it.id }),
        )

    fun validated(): DashboardConfiguration {
        val layoutOnly = copy(importEvidence = null)
        val encodedLayoutBytes = contractJson.encodeToString(serializer(), layoutOnly).toByteArray(Charsets.UTF_8).size
        if (encodedLayoutBytes > MAXIMUM_BYTES) {
            throw ConfigurationException.TooLarge()
        }
        if (version != 1 || columns !in 1..4 || title.trim().isEmpty() || title.length > 120 ||
            cards.size > 32 || cards.map { it.id }.toSet().size != cards.size
        ) {
            throw ConfigurationException.Invalid()
        }
        sections?.let { sectionList ->
            val references = sectionList.flatMap { it.cardIDs }
            val validSections = sectionList.size <= 32 &&
                sectionList.map { it.id }.toSet().size == sectionList.size &&
                sectionList.all { section ->
                    section.id.trim().isNotEmpty() && section.id.length <= 80 &&
                        section.title.trim().isNotEmpty() && section.title.length <= 120 &&
                        section.cardIDs.size <= 32
                } &&
                references.size == cards.size &&
                references.toSet() == cards.map { it.id }.toSet()
            if (!validSections) {
                throw ConfigurationException.Invalid()
            }
        }
        for (card in cards) {
            card.chart?.let { chart ->
                if (chart.seriesID.trim().isEmpty() || chart.seriesID.length > 512) {
                    throw ConfigurationException.Invalid()
                }
            }
            if (card.type == "hostChart") {
                if (card.chart == null || card.binding.hostId.isNullOrBlank()) {
                    throw ConfigurationException.Invalid()
                }
            }
            val capabilityValid = card.capability?.let { it.trim().isNotEmpty() && it.length <= 80 } ?: true
            val fieldKeys = card.binding.fieldKeys
            val fieldKeysValid = fieldKeys == null || (
                fieldKeys.size <= 32 &&
                    fieldKeys.all { it.isNotEmpty() && it.length <= 120 } &&
                    fieldKeys.toSet().size == fieldKeys.size
                )
            val fieldLabels = card.binding.fieldLabels
            val fieldLabelsValid = fieldLabels == null || (
                fieldLabels.size <= 32 &&
                    fieldLabels.all { (key, value) ->
                        key.isNotEmpty() && key.length <= 120 && value.length <= 120 &&
                            (fieldKeys == null || fieldKeys.contains(key))
                    }
                )
            if (card.id.isEmpty() || card.id.length > 80 ||
                card.type.isEmpty() || card.type.length > 80 ||
                (card.title?.length ?: 0) > 120 ||
                (card.notice?.length ?: 0) > 500 ||
                !capabilityValid ||
                card.binding.source.isEmpty() || card.binding.source.length > 120 ||
                (card.binding.hostId?.length ?: 0) > 120 ||
                !fieldKeysValid ||
                !fieldLabelsValid
            ) {
                throw ConfigurationException.Invalid()
            }
        }
        return this
    }

    fun encoded(): String {
        validated()
        val encoded = contractJson.encodeToString(serializer(), this)
        if (encoded.toByteArray(Charsets.UTF_8).size > MAXIMUM_STORED_BYTES) {
            throw ConfigurationException.TooLarge()
        }
        return encoded
    }

    companion object {
        const val MAXIMUM_BYTES = 262_144
        const val IMPORT_EVIDENCE_MAXIMUM_BYTES = 262_144
        const val MAXIMUM_STORED_BYTES = MAXIMUM_BYTES + IMPORT_EVIDENCE_MAXIMUM_BYTES + 1_024

        val contractJson: Json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
            prettyPrint = true
        }

        val STANDARD = DashboardConfiguration(
            title = "At a glance",
            cards = listOf(
                Card(
                    id = "computers",
                    type = "hosts",
                    binding = Binding(source = "beszel"),
                ),
            ),
        )

        val SHOWCASE = DashboardConfiguration(
            title = "Home overview",
            cards = STANDARD.cards + listOf(
                Card(
                    id = "books",
                    type = "statistics",
                    title = "Audiobooks",
                    binding = Binding(source = "demo:audiobookshelf"),
                    compact = true,
                ),
                Card(
                    id = "media",
                    type = "statistics",
                    binding = Binding(source = "demo:jellyfin"),
                ),
                Card(
                    id = "services",
                    type = "list",
                    binding = Binding(source = "demo:services"),
                ),
            ),
        )

        fun decode(rawJson: String): DashboardConfiguration {
            val byteCount = rawJson.toByteArray(Charsets.UTF_8).size
            if (byteCount > MAXIMUM_STORED_BYTES) {
                throw ConfigurationException.TooLarge()
            }
            val candidate = try {
                contractJson.decodeFromString(serializer(), rawJson)
            } catch (e: SerializationException) {
                throw ConfigurationException.Invalid(e.message ?: "Invalid configuration JSON.")
            } catch (e: IllegalArgumentException) {
                throw ConfigurationException.Invalid(e.message ?: "Invalid configuration JSON.")
            }
            if (byteCount > MAXIMUM_BYTES && candidate.importEvidence == null) {
                throw ConfigurationException.TooLarge()
            }
            return candidate.validated()
        }
    }
}
