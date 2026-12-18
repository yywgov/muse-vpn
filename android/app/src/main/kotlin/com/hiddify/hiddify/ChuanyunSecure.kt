package com.hiddify.hiddify

// 穿云 1.35.2 #2 - 订阅地址加密用的系统密钥库通道（com.chuanyun.app/secure）。
// Dart 侧生成一把随机数据密钥（AES-256），这里用 Android Keystore 里不可导出的 AES/GCM 密钥把它包起来 / 解开；
// 订阅地址本身在 Dart 里用数据密钥加密（lib/features/muse/data/secure_store.dart）。不加任何依赖。
// Part of 穿云 (GPLv3).

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

object ChuanyunSecure : MethodChannel.MethodCallHandler {
    const val channelName = "com.chuanyun.app/secure"
    private const val alias = "chuanyun_subscription_key"
    private const val ivLen = 12
    private const val tagBits = 128

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(alias, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    /** iv(12) + 密文 + tag */
    fun wrap(data: ByteArray): ByteArray {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        return c.iv + c.doFinal(data)
    }

    fun unwrap(blob: ByteArray): ByteArray {
        require(blob.size > ivLen) { "wrapped key too short" }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(tagBits, blob.copyOfRange(0, ivLen)))
        return c.doFinal(blob.copyOfRange(ivLen, blob.size))
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "available" -> result.success(true)
                "wrap" -> result.success(wrap(call.argument<ByteArray>("data") ?: ByteArray(0)))
                "unwrap" -> result.success(unwrap(call.argument<ByteArray>("data") ?: ByteArray(0)))
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("secure", e.javaClass.simpleName, null)
        }
    }
}
