package com.miradita.companion.security

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

class OriginCredentialStoreTest {

    @Test
    fun `normalizes origins and rejects unsafe URLs`() {
        assertEquals(
            "https://beszel.home.local",
            SourceAuthorizationReference.originOf("HTTPS://Beszel.Home.Local:443/api/collections"),
        )
        assertEquals(
            "http://192.168.1.50:8090",
            SourceAuthorizationReference.originOf("http://192.168.1.50:8090/path?x=1"),
        )

        assertThrows(SourceAuthorizationException.InvalidOrigin::class.java) {
            SourceAuthorizationReference.originOf("https://user:pass@example.com")
        }
        assertThrows(SourceAuthorizationException.InvalidOrigin::class.java) {
            SourceAuthorizationReference.originOf("ftp://example.com")
        }
        assertThrows(SourceAuthorizationException.InvalidOrigin::class.java) {
            SourceAuthorizationReference.originOf("https://example.com/with space")
        }
    }

    @Test
    fun `enforces origin match and redacts credential toString`() {
        val ref = SourceAuthorizationReference.create("https://hub.example.com", AuthMethod.BEARER)
        ref.validateEndpoint("https://hub.example.com/api/health")

        assertThrows(SourceAuthorizationException.OriginMismatch::class.java) {
            ref.validateEndpoint("https://other.example.com/api/health")
        }

        val cred = SourceCredential(method = AuthMethod.BEARER, secret = "super-secret-token")
        assertEquals("SourceCredential(<redacted>)", cred.toString())
        assertEquals("Bearer super-secret-token", cred.authorizationHeader())
    }

    @Test
    fun `Remember vs sessionOnly vs Forget lifecycle`() = runTest {
        val store = InMemoryOriginCredentialStore()
        val service = SourceAuthorizationService(store)
        val ref = SourceAuthorizationReference.create("https://ha.local:8123", AuthMethod.BEARER)
        val cred = SourceCredential(method = AuthMethod.BEARER, secret = "tok-123")

        assertEquals(SourceAuthorizationService.State.MISSING, service.state(ref))

        service.save(cred, ref, remember = false)
        assertEquals(SourceAuthorizationService.State.SESSION_ONLY, service.state(ref))
        assertNull(store.load(ref))

        service.save(cred, ref, remember = true)
        assertEquals(SourceAuthorizationService.State.REMEMBERED, service.state(ref))
        assertEquals(cred, store.load(ref))

        service.forget(ref)
        assertEquals(SourceAuthorizationService.State.MISSING, service.state(ref))
        assertNull(store.load(ref))
        assertNull(service.retainedCredential(ref))
    }
}
