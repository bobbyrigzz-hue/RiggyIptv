package com.riggyiptv.app.core

import java.io.FileNotFoundException
import java.io.IOException
import java.net.ConnectException
import java.net.MalformedURLException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLException

class HttpStatusException(val code: Int) : IOException("HTTP $code")

/** Strips usernames, passwords and tokens from text before it is shown or logged. */
object Redact {
    private val queryRegex = Regex("""(?i)\b(username|password|user|pass|pwd|token|auth)=([^&\s"']+)""")
    private val pathRegex = Regex("""(?i)/(live|movie|series|timeshift)/([^/\s]+)/([^/\s]+)/""")
    private val userInfoRegex = Regex("""://[^/@\s]+@""")

    fun text(input: String?, secrets: Collection<String> = emptyList()): String {
        var s = input ?: return ""
        s = queryRegex.replace(s) { "${it.groupValues[1]}=***" }
        s = pathRegex.replace(s) { "/${it.groupValues[1]}/***/***/" }
        s = userInfoRegex.replace(s, "://***@")
        for (secret in secrets) if (secret.length >= 3) s = s.replace(secret, "***")
        return s
    }
}

object Errors {
    private val BROKEN_OFF = Regex("reset|broken pipe|unexpected end|connection abort|connection closed|prematurely", RegexOption.IGNORE_CASE)

    /** What to do about a secure connection that couldn't be made. */
    fun secure(e: Throwable): String =
        if (generateSequence(e) { it.cause }.take(6).any { it is java.security.cert.CertificateException || it is java.security.cert.CertPathValidatorException || it is javax.net.ssl.SSLPeerUnverifiedException })
            "This server's security certificate isn't valid or has run out. If your provider also gave you an address that starts with http://, use that one, or ask your provider."
        else "This server doesn't answer on https. If your provider gave you an address that starts with http://, use that one."

    /** Converts any failure into a short, actionable message that never contains credentials. */
    fun friendly(e: Throwable, secrets: Collection<String> = emptyList()): String {
        val msg = when (e) {
            is UserFacingException -> e.message.orEmpty()
            is HttpStatusException -> when (e.code) {
                401, 403 -> "The provider refused access (HTTP ${e.code}). The account may have expired, the details may be wrong, or too many devices are connected."
                404 -> "The address wasn't found on the server (HTTP 404). Check the URL."
                407 -> "A proxy is blocking the connection (HTTP 407)."
                429 -> "The provider is limiting requests (HTTP 429). Wait a minute and try again."
                in 500..599 -> "The provider's server had a problem (HTTP ${e.code}). Try again later."
                else -> "The server answered with HTTP ${e.code}."
            }
            is UnknownHostException -> "The server address couldn't be found. Check the address and your internet connection."
            is SocketTimeoutException -> "The server took too long to respond. Your connection or the provider may be slow; try again."
            is java.net.NoRouteToHostException -> "The server can't be reached. Check your internet connection, or try again later."
            is ConnectException -> if (e.message.orEmpty().contains("unreachable", true)) "There's no internet connection. Check this device's network settings."
                else "Couldn't connect to the server. Check the address and port, or try again later."
            is SSLException -> secure(e)
            is MalformedURLException -> "That address isn't a valid URL. It should start with http:// or https://."
            is FileNotFoundException -> "The file or address couldn't be found."
            is JsonException -> "The server sent an unexpected response. Check that this is an Xtream Codes server address."
            is OutOfMemoryError -> "This playlist is too large for this device's memory."
            is IOException -> if (e is java.io.EOFException || BROKEN_OFF.containsMatchIn(e.message.orEmpty())) "The provider's server broke off the connection. Try again in a moment."
                else "Network error: ${e.message ?: e.javaClass.simpleName}"
            is LinkageError, is ExceptionInInitializerError ->
                "Something went wrong inside RiggyIPTV (internal error ${e.javaClass.simpleName}). Please report this."
            else -> e.message?.takeIf { it.length > 6 && ' ' in it }
                ?: "Something went wrong inside RiggyIPTV (${e.javaClass.simpleName}${e.message?.let { ": $it" }.orEmpty()})."
        }
        return Redact.text(msg, secrets)
    }
}
