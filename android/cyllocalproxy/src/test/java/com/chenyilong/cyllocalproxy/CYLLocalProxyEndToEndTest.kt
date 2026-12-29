package com.chenyilong.cyllocalproxy

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.DataInputStream
import java.io.EOFException
import java.io.File
import java.io.FileInputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.nio.file.Files
import java.security.KeyStore
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import javax.net.ssl.ExtendedSSLSession
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManagerFactory

/** Runs the proxy against servers on 127.0.0.1, with host names that only the proxy's mapping can resolve. */
class CYLLocalProxyEndToEndTest {
    private val proxy = CYLLocalProxy().apply { fallbackToSystemDns = false }
    private val closeables = mutableListOf<AutoCloseable>()

    @After
    fun tearDown() {
        proxy.stop()
        closeables.forEach { runCatching { it.close() } }
    }

    /** Reads one byte at a time: bytes after the blank line stay in the socket for the caller. */
    private fun readHead(socket: Socket): String {
        val head = StringBuilder()
        while (!head.endsWith("\r\n\r\n")) {
            val b = socket.getInputStream().read()
            check(b >= 0) { "the stream ended after: $head" }
            head.append(b.toChar())
        }
        return head.toString()
    }

    private fun readText(socket: Socket, length: Int): String {
        val bytes = ByteArray(length)
        try {
            DataInputStream(socket.getInputStream()).readFully(bytes)
        } catch (e: EOFException) {
            throw AssertionError("the stream ended before $length bytes arrived", e)
        }
        return String(bytes, Charsets.ISO_8859_1)
    }

    @Test
    fun connectTunnelRelaysBytesToTheMappedAddress() {
        val origin = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1")).also { closeables += it }
        val echoed = CompletableFuture.runAsync {
            origin.accept().use { s ->
                s.soTimeout = 5_000
                s.getOutputStream().write(readText(s, 4).toByteArray())
            }
        }
        proxy.setHostMappings(mapOf("echo.cyl.invalid" to "127.0.0.1"))
        val port = proxy.start()

        Socket("127.0.0.1", port).use { c ->
            c.soTimeout = 5_000
            c.getOutputStream().write("CONNECT echo.cyl.invalid:${origin.localPort} HTTP/1.1\r\n\r\nping".toByteArray())
            val head = readHead(c)
            assertTrue(head, head.startsWith("HTTP/1.1 200"))
            assertEquals("ping", readText(c, 4))
        }
        echoed.get(5, TimeUnit.SECONDS)
    }

    @Test
    fun plainHttpIsForwardedInOriginForm() {
        val origin = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1")).also { closeables += it }
        val seen = CompletableFuture.supplyAsync {
            origin.accept().use { s ->
                val head = readHead(s)
                s.getOutputStream().write(
                    "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".toByteArray())
                head
            }
        }
        proxy.setHostMappings(mapOf("plain.cyl.invalid" to "127.0.0.1"))
        val port = proxy.start()

        Socket("127.0.0.1", port).use { c ->
            c.getOutputStream().write(
                ("GET http://plain.cyl.invalid:${origin.localPort}/x?y=1 HTTP/1.1\r\nHost: plain.cyl.invalid\r\n" +
                    "Proxy-Connection: keep-alive\r\n\r\n").toByteArray(),
            )
            val response = String(c.getInputStream().readBytes())
            assertTrue(response, response.endsWith("\r\n\r\nok"))
        }
        val head = seen.get(5, TimeUnit.SECONDS)
        assertTrue(head, head.startsWith("GET /x?y=1 HTTP/1.1\r\n"))
        assertTrue(head, head.contains("\r\nConnection: close\r\n"))
        assertTrue(head, !head.contains("Proxy-Connection"))
    }

    @Test
    fun unknownHostGets502() {
        val port = proxy.start()
        Socket("127.0.0.1", port).use { c ->
            c.getOutputStream().write("CONNECT nowhere.cyl.invalid:443 HTTP/1.1\r\n\r\n".toByteArray())
            assertTrue(readHead(c).startsWith("HTTP/1.1 502"))
        }
    }

    /**
     * The point of the proxy: an HTTPS client connects through it to a host name that DNS cannot resolve; the TLS
     * server sees that host name in SNI, and the client's certificate check for that name passes.
     */
    @Test
    fun httpsThroughTheProxyKeepsTheHostNameForSniAndCertificateChecks() {
        val host = "api.cyl.test"
        val password = "changeit".toCharArray()
        val dir = Files.createTempDirectory("cylproxy").toFile()
        val keystore = File(dir, "server.p12")
        val keytool = File(System.getProperty("java.home"), "bin/keytool").path
        val process = ProcessBuilder(
            keytool, "-genkeypair", "-alias", "server", "-keyalg", "EC", "-groupname", "secp256r1",
            "-dname", "CN=$host", "-ext", "SAN=dns:$host", "-validity", "2",
            "-storetype", "PKCS12", "-keystore", keystore.path, "-storepass", String(password),
        ).redirectErrorStream(true).start()
        assertEquals(process.inputStream.bufferedReader().readText(), 0, process.waitFor())

        val ks = KeyStore.getInstance("PKCS12").apply { FileInputStream(keystore).use { load(it, password) } }
        val serverContext = SSLContext.getInstance("TLSv1.3").apply {
            init(KeyManagerFactory.getInstance("PKIX").apply { init(ks, password) }.keyManagers, null, null)
        }
        val trustStore = KeyStore.getInstance("PKCS12").apply {
            load(null, null)
            setCertificateEntry("server", ks.getCertificate("server"))
        }
        val clientContext = SSLContext.getInstance("TLSv1.3").apply {
            init(null, TrustManagerFactory.getInstance("PKIX").apply { init(trustStore) }.trustManagers, null)
        }

        val server = serverContext.serverSocketFactory
            .createServerSocket(0, 50, InetAddress.getByName("127.0.0.1")) as SSLServerSocket
        closeables += server
        val sni = CompletableFuture.supplyAsync {
            (server.accept() as SSLSocket).use { s ->
                s.startHandshake()
                val names = (s.session as ExtendedSSLSession).requestedServerNames
                readHead(s)
                s.outputStream.write(
                    "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".toByteArray())
                s.outputStream.flush()
                names.filterIsInstance<SNIHostName>().map { it.asciiName }
            }
        }

        proxy.setHostMappings(mapOf(host to "127.0.0.1"))
        val proxyPort = proxy.start()
        // What a WebView does: CONNECT, then TLS over the tunnel to the host name, with host name verification on.
        Socket("127.0.0.1", proxyPort).use { raw ->
            raw.getOutputStream().write(
                "CONNECT $host:${server.localPort} HTTP/1.1\r\nHost: $host\r\n\r\n".toByteArray())
            assertTrue(readHead(raw).startsWith("HTTP/1.1 200"))
            val tls = clientContext.socketFactory.createSocket(raw, host, server.localPort, false) as SSLSocket
            tls.sslParameters = tls.sslParameters.apply { endpointIdentificationAlgorithm = "HTTPS" }
            tls.startHandshake()
            tls.outputStream.write("GET /hello HTTP/1.1\r\nHost: $host\r\nConnection: close\r\n\r\n".toByteArray())
            tls.outputStream.flush()
            val response = String(tls.inputStream.readBytes())
            assertTrue(response, response.startsWith("HTTP/1.1 200") && response.endsWith("ok"))
        }
        assertEquals(listOf(host), sni.get(5, TimeUnit.SECONDS))
        dir.deleteRecursively()
    }

    @Test
    fun restartPrefersTheSamePort() {
        var port = proxy.start()
        // Repeated: on Linux a port can stay taken for a moment after its socket is closed during accept().
        repeat(50) {
            Thread.sleep(2) // the accept thread is then inside accept()
            proxy.stop()
            assertEquals(port, proxy.start(port).also { again -> port = again })
        }
    }
}
