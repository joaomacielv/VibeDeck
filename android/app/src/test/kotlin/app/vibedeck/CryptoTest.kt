package app.vibedeck

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

/** Os mesmos vetores estão em mac/Tests: garantem que os dois lados falam a mesma língua. */
class CryptoTest {
    private val secret = ByteArray(32) { it.toByte() }
    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }

    @Test fun vectors() {
        fun b(n: Int, size: Int) = ByteArray(size) { n.toByte() }
        val th = DeckCrypto.transcript(b(1, 32), b(2, 65), b(3, 65))
        val k = DeckCrypto.hkdf(secret, th, "c2s")
        val ch = SealedChannel(k, k)
        ch.seal("um".toByteArray())
        assertEquals("478394c99590c53539fbb479a93dec8849455fea71c5b6aa407122cf4a42d72f", hex(th))
        assertEquals("818196", DeckCrypto.code(th))
        assertEquals("7e32c45db8931f1f563329539088779647bcee1da798d70b9d2500b986efd42f", hex(k))
        assertEquals("e71bc3892595bca9acf1904568d8dcc2d710b9cc6258d7833d6b418ca4b2db56", hex(DeckCrypto.proof(secret, "phone", th)))
        assertEquals("654e1fd775bf0306dd895b131807f1c0d67cd57b", hex(ch.seal("dois".toByteArray())))
    }

    @Test fun offCurvePointIsRejected() {
        val p = DeckCrypto.newKeyPair()
        val bad = DeckCrypto.encode(DeckCrypto.newKeyPair().public as java.security.interfaces.ECPublicKey).also { it[64] = (it[64] + 1).toByte() }
        assert(runCatching { DeckCrypto.agree(p, bad) }.isFailure)
    }

    @Test fun agreement() {
        repeat(40) { // cobre coordenadas com zeros à esquerda
            val a = DeckCrypto.newKeyPair()
            assertEquals(65, DeckCrypto.encode(a.public as java.security.interfaces.ECPublicKey).size)
        }
    }

    @Test fun replayIsRejected() {
        val a = SealedChannel(secret, secret); val b = SealedChannel(secret, secret)
        val m = a.seal("oi".toByteArray())
        assertArrayEquals("oi".toByteArray(), b.open(m))
        assert(runCatching { b.open(m) }.isFailure)
    }
}
