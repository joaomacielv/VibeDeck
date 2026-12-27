package app.vibedeck

import java.math.BigInteger
import java.nio.ByteBuffer
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.interfaces.ECPublicKey
import java.security.spec.ECFieldFp
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECPoint
import java.security.spec.ECPublicKeySpec
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Espelho de Crypto.swift no Mac: qualquer mudança precisa ser feita nos dois lados. */
object DeckCrypto {
    fun sha256(vararg parts: ByteArray): ByteArray =
        MessageDigest.getInstance("SHA-256").run { parts.forEach(::update); digest() }

    fun newKeyPair(): KeyPair =
        KeyPairGenerator.getInstance("EC").run { initialize(ECGenParameterSpec("secp256r1")); generateKeyPair() }

    /** Ponto sem compressão: 04 || X || Y. */
    fun encode(key: ECPublicKey): ByteArray = byteArrayOf(4) + fixed32(key.w.affineX) + fixed32(key.w.affineY)

    private fun fixed32(v: BigInteger): ByteArray {
        val b = v.toByteArray().dropWhile { it == 0.toByte() }.toByteArray()
        return ByteArray(32 - b.size) + b
    }

    fun transcript(commit: ByteArray, mac: ByteArray, phone: ByteArray) = sha256("vibedeck-v2".toByteArray(), commit, mac, phone)

    fun code(transcript: ByteArray): String {
        val n = ByteBuffer.wrap(sha256("sas".toByteArray(), transcript)).int.toLong() and 0xFFFFFFFFL
        return (n % 1_000_000).toString().padStart(6, '0')
    }

    fun agree(pair: KeyPair, mac: ByteArray): ByteArray {
        require(mac.size == 65 && mac[0] == 4.toByte())
        val params = (pair.public as ECPublicKey).params
        val x = BigInteger(1, mac.copyOfRange(1, 33))
        val y = BigInteger(1, mac.copyOfRange(33, 65))
        // Recusa pontos fora da curva, que poderiam vazar a chave.
        val q = (params.curve.field as ECFieldFp).p
        require(x < q && y < q && y.multiply(y).mod(q) == (x.pow(3) + params.curve.a * x + params.curve.b).mod(q))
        val peer = KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(ECPoint(x, y), params))
        return KeyAgreement.getInstance("ECDH").run { init(pair.private); doPhase(peer, true); generateSecret() }
    }

    fun proof(secret: ByteArray, role: String, transcript: ByteArray): ByteArray =
        Mac.getInstance("HmacSHA256").run { init(SecretKeySpec(secret, "HmacSHA256")); doFinal(role.toByteArray() + transcript) }

    /** HKDF-SHA256 com saída de 32 bytes (um único bloco). */
    fun hkdf(ikm: ByteArray, salt: ByteArray, info: String): ByteArray {
        fun hmac(key: ByteArray, data: ByteArray) =
            Mac.getInstance("HmacSHA256").run { init(SecretKeySpec(key, "HmacSHA256")); doFinal(data) }
        return hmac(hmac(salt, ikm), info.toByteArray() + 1)
    }
}

class SealedChannel(send: ByteArray, recv: ByteArray) {
    private val sendKey = SecretKeySpec(send, "AES")
    private val recvKey = SecretKeySpec(recv, "AES")
    private var sent = 0L
    private var received = 0L

    private fun cipher(mode: Int, key: SecretKeySpec, n: Long) = Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(mode, key, GCMParameterSpec(128, ByteBuffer.allocate(12).putInt(0).putLong(n).array()))
    }

    fun seal(d: ByteArray): ByteArray = cipher(Cipher.ENCRYPT_MODE, sendKey, sent++).doFinal(d)
    fun open(d: ByteArray): ByteArray = cipher(Cipher.DECRYPT_MODE, recvKey, received).doFinal(d).also { received++ }
}
