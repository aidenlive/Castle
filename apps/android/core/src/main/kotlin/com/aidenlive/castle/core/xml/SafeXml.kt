package com.aidenlive.castle.core.xml

import org.w3c.dom.Document
import org.w3c.dom.Element
import org.w3c.dom.Node
import java.io.ByteArrayInputStream
import javax.xml.parsers.DocumentBuilderFactory

class XmlException(message: String, cause: Throwable? = null) : Exception(message, cause)

/**
 * XML from devices on the network is untrusted. DOCTYPE declarations are refused outright
 * (no entity expansion, no external fetches) before the parser sees the text, because
 * Android's parser does not support every hardening feature the JVM's does.
 */
object SafeXml {
    private val DOCTYPE = Regex("<!DOCTYPE", RegexOption.IGNORE_CASE)
    private val ENTITY = Regex("<!ENTITY", RegexOption.IGNORE_CASE)

    fun parse(text: String): Document {
        if (DOCTYPE.containsMatchIn(text) || ENTITY.containsMatchIn(text)) throw XmlException("XML with a DOCTYPE is refused")
        val factory = DocumentBuilderFactory.newInstance()
        factory.isNamespaceAware = true
        factory.isExpandEntityReferences = false
        factory.isValidating = false
        trySet { factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true) }
        trySet { factory.setFeature("http://xml.org/sax/features/external-general-entities", false) }
        trySet { factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false) }
        trySet { factory.setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false) }
        return try {
            val builder = factory.newDocumentBuilder()
            builder.setErrorHandler(null)
            // Strip a UTF-8 BOM and any leading whitespace some devices send.
            val clean = text.trimStart('﻿', ' ', '\r', '\n', '\t')
            builder.parse(ByteArrayInputStream(clean.toByteArray(Charsets.UTF_8)))
        } catch (e: Exception) {
            throw XmlException("Malformed XML: ${e.message}", e)
        }
    }

    private inline fun trySet(block: () -> Unit) {
        try {
            block()
        } catch (_: Exception) {
            // Feature unsupported on this platform; the DOCTYPE pre-check still applies.
        }
    }

    /** Escapes text for element content and attribute values. */
    fun escape(s: String): String {
        val sb = StringBuilder(s.length + 16)
        for (c in s) {
            when (c) {
                '&' -> sb.append("&amp;")
                '<' -> sb.append("&lt;")
                '>' -> sb.append("&gt;")
                '"' -> sb.append("&quot;")
                '\'' -> sb.append("&apos;")
                else -> if (c < ' ' && c != '\n' && c != '\r' && c != '\t') Unit else sb.append(c)
            }
        }
        return sb.toString()
    }
}

/** Namespace-agnostic helpers: device XML mixes default namespaces freely. */
internal fun Node.localNameOrName(): String = (localName ?: nodeName).substringAfter(':')

internal fun Element.children(name: String): List<Element> {
    val out = ArrayList<Element>()
    val nodes = childNodes
    for (i in 0 until nodes.length) {
        val n = nodes.item(i)
        if (n is Element && n.localNameOrName() == name) out += n
    }
    return out
}

internal fun Element.child(name: String): Element? = children(name).firstOrNull()

internal fun Element.childText(name: String): String? = child(name)?.textContent?.trim()?.takeIf { it.isNotEmpty() }

/** Every descendant element with this local name, depth first. */
internal fun Element.descendants(name: String): List<Element> {
    val out = ArrayList<Element>()
    fun walk(e: Element) {
        val nodes = e.childNodes
        for (i in 0 until nodes.length) {
            val n = nodes.item(i)
            if (n is Element) {
                if (n.localNameOrName() == name) out += n
                walk(n)
            }
        }
    }
    walk(this)
    return out
}
