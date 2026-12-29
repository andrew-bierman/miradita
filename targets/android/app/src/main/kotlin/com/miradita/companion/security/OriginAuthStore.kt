package com.miradita.companion.security

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.net.URI
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

sealed class SourceAuthorizationException(message: String) : IllegalArgumentException(message) {
    class InvalidOrigin :
        SourceAuthorizationException("Enter an HTTP or HTTPS server address without embedded credentials.")

    class InvalidCredential :
        SourceAuthorizationException("Enter valid credentials. Basic usernames cannot contain a colon; bearer tokens cannot contain whitespace or control characters.")

    class OriginMismatch :
        SourceAuthorizationException("This connection belongs to a different server. Choose credentials for this exact address.")

    class CredentialsRequired :
        SourceAuthorizationException("This source needs credentials. Open its connection in Settings.")

    class CredentialsRejected :
        SourceAuthorizationException("The server rejected these credentials. Open the source connection in Settings to correct them.")

    class SecureStorage(cause: Throwable? = null) :
        SourceAuthorizationException("Secure source storage is unavailable. Your saved settings were not changed.") {
        init {
            if (cause != null) initCause(cause)
        }
    }
}

@Serializable
enum class AuthMethod {
    @SerialName("basic")
    BASIC,

    @SerialName("bearer")
    BEARER,
}

@Serializable
data class SourceAuthorizationReference(
    val id: String = UUID.randomUUID().toString(),
    val origin: String,
    val method: AuthMethod,
    val version: Int = 1,
) {
    init {
        if (version != 1) throw SourceAuthorizationException.InvalidOrigin()
        originOf(origin)
    }

    fun validateEndpoint(endpoint: String) {
        if (originOf(endpoint) != origin) {
            throw SourceAuthorizationException.OriginMismatch()
        }
    }

    companion object {
        fun create(
            rawOrigin: String,
            method: AuthMethod,
            id: String = UUID.randomUUID().toString(),
        ): SourceAuthorizationReference = SourceAuthorizationReference(
            id = id,
            origin = originOf(rawOrigin),
            method = method,
            version = 1,
        )

        fun originOf(rawUrl: String): String {
            if (rawUrl.isEmpty() || rawUrl.any { it.isWhitespace() || it.isISOControl() }) {
                throw SourceAuthorizationException.InvalidOrigin()
            }
            val uri = try {
                URI(rawUrl)
            } catch (_: Exception) {
                throw SourceAuthorizationException.InvalidOrigin()
            }
            val scheme = uri.scheme?.lowercase() ?: throw SourceAuthorizationException.InvalidOrigin()
            if (scheme != "http" && scheme != "https") {
                throw SourceAuthorizationException.InvalidOrigin()
            }
            if (uri.rawUserInfo != null) {
                throw SourceAuthorizationException.InvalidOrigin()
            }
            val host = uri.host?.lowercase()?.takeIf { it.isNotEmpty() }
                ?: throw SourceAuthorizationException.InvalidOrigin()
            val port = uri.port
            if (port != -1 && port !in 1..65535) {
                throw SourceAuthorizationException.InvalidOrigin()
            }
            val defaultPort = if (scheme == "https") 443 else 80
            val portSuffix = if (port == -1 || port == defaultPort) "" else ":$port"
            return "$scheme://$host$portSuffix"
        }
    }
}

class SourceCredential(
    val method: AuthMethod,
    internal val username: String = "",
    internal val secret: String,
) {
    init {
        val secretBytes = secret.toByteArray(Charsets.UTF_8).size
        val usernameBytes = username.toByteArray(Charsets.UTF_8).size
        val validSecret = secret.isNotEmpty() && secretBytes <= 65_536
        val validBasic = method != AuthMethod.BASIC || (
            username.isNotEmpty() &&
                usernameBytes <= 65_536 &&
                !username.contains(':') &&
                username.none { it.isISOControl() }
            )
        val validBearer = method != AuthMethod.BEARER ||
            secret.none { it.isWhitespace() || it.isISOControl() }

        if (!validSecret || !validBasic || !validBearer) {
            throw SourceAuthorizationException.InvalidCredential()
        }
    }

    fun authorizationHeader(): String = when (method) {
        AuthMethod.BASIC -> {
            val raw = "$username:$secret".toByteArray(Charsets.UTF_8)
            "Basic " + java.util.Base64.getEncoder().encodeToString(raw)
        }
        AuthMethod.BEARER -> "Bearer $secret"
    }

    override fun toString(): String = "SourceCredential(<redacted>)"

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is SourceCredential) return false
        return method == other.method && username == other.username && secret == other.secret
    }

    override fun hashCode(): Int {
        var result = method.hashCode()
        result = 31 * result + username.hashCode()
        result = 31 * result + secret.hashCode()
        return result
    }
}

interface OriginCredentialStore {
    fun load(reference: SourceAuthorizationReference): SourceCredential?
    fun save(credential: SourceCredential, reference: SourceAuthorizationReference)
    fun delete(reference: SourceAuthorizationReference)
    fun clearAll()
}

class InMemoryOriginCredentialStore : OriginCredentialStore {
    private val lock = Any()
    private val values = mutableMapOf<SourceAuthorizationReference, SourceCredential>()

    override fun load(reference: SourceAuthorizationReference): SourceCredential? =
        synchronized(lock) { values[reference] }

    override fun save(credential: SourceCredential, reference: SourceAuthorizationReference) {
        if (credential.method != reference.method) {
            throw SourceAuthorizationException.InvalidCredential()
        }
        synchronized(lock) {
            values[reference] = credential
        }
    }

    override fun delete(reference: SourceAuthorizationReference) {
        synchronized(lock) {
            values.remove(reference)
        }
    }

    override fun clearAll() {
        synchronized(lock) {
            values.clear()
        }
    }
}

/**
 * Device-local, non-exportable origin-scoped credential storage backed by Android Keystore AES-GCM.
 */
class AndroidKeystoreOriginCredentialStore(
    context: Context,
    private val keyAlias: String = "miradita.source_credentials.v1",
    prefsName: String = "miradita_source_credentials_v1",
) : OriginCredentialStore {

    @Serializable
    private data class StoredPayload(
        val reference: SourceAuthorizationReference,
        val username: String,
        val secret: String,
    )

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
    private val lock = Any()
    private val json = Json { ignoreUnknownKeys = false }

    override fun load(reference: SourceAuthorizationReference): SourceCredential? = synchronized(lock) {
        val encoded = prefs.getString(storageKey(reference), null) ?: return null
        return try {
            val parts = encoded.split(":", limit = 2)
            if (parts.size != 2) throw SourceAuthorizationException.SecureStorage()
            val iv = Base64.decode(parts[0], Base64.NO_WRAP)
            val cipherText = Base64.decode(parts[1], Base64.NO_WRAP)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
            val plain = cipher.doFinal(cipherText).toString(Charsets.UTF_8)
            val payload = json.decodeFromString(StoredPayload.serializer(), plain)
            if (payload.reference != reference) {
                throw SourceAuthorizationException.SecureStorage()
            }
            SourceCredential(
                method = reference.method,
                username = payload.username,
                secret = payload.secret,
            )
        } catch (e: SourceAuthorizationException) {
            throw e
        } catch (e: Exception) {
            throw SourceAuthorizationException.SecureStorage(e)
        }
    }

    override fun save(credential: SourceCredential, reference: SourceAuthorizationReference) {
        if (credential.method != reference.method) {
            throw SourceAuthorizationException.InvalidCredential()
        }
        synchronized(lock) {
            try {
                val payload = StoredPayload(
                    reference = reference,
                    username = credential.username,
                    secret = credential.secret,
                )
                val plain = json.encodeToString(StoredPayload.serializer(), payload).toByteArray(Charsets.UTF_8)
                val cipher = Cipher.getInstance(TRANSFORMATION)
                cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
                val cipherText = cipher.doFinal(plain)
                val ivB64 = Base64.encodeToString(cipher.iv, Base64.NO_WRAP)
                val ctB64 = Base64.encodeToString(cipherText, Base64.NO_WRAP)
                val committed = prefs.edit().putString(storageKey(reference), "$ivB64:$ctB64").commit()
                if (!committed) {
                    throw SourceAuthorizationException.SecureStorage()
                }
            } catch (e: SourceAuthorizationException) {
                throw e
            } catch (e: Exception) {
                throw SourceAuthorizationException.SecureStorage(e)
            }
        }
    }

    override fun delete(reference: SourceAuthorizationReference) {
        synchronized(lock) {
            val committed = prefs.edit().remove(storageKey(reference)).commit()
            if (!committed) {
                throw SourceAuthorizationException.SecureStorage()
            }
        }
    }

    override fun clearAll() {
        synchronized(lock) {
            val committed = prefs.edit().clear().commit()
            if (!committed) {
                throw SourceAuthorizationException.SecureStorage()
            }
        }
    }

    private fun storageKey(reference: SourceAuthorizationReference): String =
        "${reference.id}:${reference.origin}:${reference.method.name}"

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(keyAlias, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            keyAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private companion object {
        const val ANDROID_KEYSTORE = "AndroidKeyStore"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val GCM_TAG_BITS = 128
    }
}

class SourceAuthorizationService(
    private val store: OriginCredentialStore = InMemoryOriginCredentialStore(),
) {
    enum class State {
        MISSING,
        REMEMBERED,
        SESSION_ONLY,
    }

    data class RetainedCredential(
        val credential: SourceCredential,
        val remembered: Boolean,
    )

    private val mutex = Mutex()
    private val sessionOnly = mutableMapOf<SourceAuthorizationReference, SourceCredential>()
    private val forgotten = mutableSetOf<SourceAuthorizationReference>()

    suspend fun state(reference: SourceAuthorizationReference): State = mutex.withLock {
        if (forgotten.contains(reference)) return State.MISSING
        if (sessionOnly.containsKey(reference)) return State.SESSION_ONLY
        return if (loadSecure(reference) != null) State.REMEMBERED else State.MISSING
    }

    suspend fun retainedCredential(reference: SourceAuthorizationReference): RetainedCredential? = mutex.withLock {
        if (forgotten.contains(reference)) return null
        sessionOnly[reference]?.let { return RetainedCredential(it, remembered = false) }
        return loadSecure(reference)?.let { RetainedCredential(it, remembered = true) }
    }

    suspend fun save(
        credential: SourceCredential,
        reference: SourceAuthorizationReference,
        remember: Boolean,
    ) = mutex.withLock {
        if (credential.method != reference.method) {
            throw SourceAuthorizationException.InvalidCredential()
        }
        forgotten.remove(reference)
        if (remember) {
            sessionOnly.remove(reference)
            try {
                store.save(credential, reference)
            } catch (e: SourceAuthorizationException) {
                throw e
            } catch (e: Exception) {
                throw SourceAuthorizationException.SecureStorage(e)
            }
        } else {
            try {
                store.delete(reference)
            } catch (e: SourceAuthorizationException) {
                throw e
            } catch (e: Exception) {
                throw SourceAuthorizationException.SecureStorage(e)
            }
            sessionOnly[reference] = credential
        }
    }

    suspend fun forget(reference: SourceAuthorizationReference) = mutex.withLock {
        sessionOnly.remove(reference)
        forgotten.add(reference)
        try {
            store.delete(reference)
        } catch (e: SourceAuthorizationException) {
            throw e
        } catch (e: Exception) {
            throw SourceAuthorizationException.SecureStorage(e)
        }
    }

    private fun loadSecure(reference: SourceAuthorizationReference): SourceCredential? = try {
        store.load(reference)
    } catch (e: SourceAuthorizationException) {
        throw e
    } catch (e: Exception) {
        throw SourceAuthorizationException.SecureStorage(e)
    }
}
