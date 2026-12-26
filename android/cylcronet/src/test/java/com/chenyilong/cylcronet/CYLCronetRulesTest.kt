package com.chenyilong.cylcronet

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CYLCronetRulesTest {
    @Test
    fun rulesAreSortedAndJoined() {
        val rules = CYLCronet.hostResolverRules(mapOf("img.example.com" to "203.0.113.20", "api.example.com" to "203.0.113.10"))
        assertEquals("MAP api.example.com 203.0.113.10, MAP img.example.com 203.0.113.20", rules)
    }

    @Test
    fun ipv6IsBracketed() {
        assertEquals("MAP api.example.com [2001:db8::1]", CYLCronet.hostResolverRules(mapOf("api.example.com" to "2001:db8::1")))
    }

    @Test
    fun experimentalOptionsJson() {
        assertEquals(
            "{\"HostResolverRules\":{\"host_resolver_rules\":\"MAP api.example.com 203.0.113.10\"}}",
            CYLCronet.experimentalOptions(mapOf("api.example.com" to "203.0.113.10")),
        )
        assertNull(CYLCronet.experimentalOptions(emptyMap()))
    }

    @Test(expected = IllegalArgumentException::class)
    fun quotesAreRefused() {
        CYLCronet.hostResolverRules(mapOf("api.example.com\"" to "203.0.113.10"))
    }
}
// Temporary: makes SonarCloud analyze this file in pull request 35; reverted by the next commit.
