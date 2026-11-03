package com.aidenlive.castle.core

import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonArray
import com.aidenlive.castle.core.json.JsonBool
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import com.aidenlive.castle.core.json.JsonValue
import java.io.File

/** Loads packages/contracts/fixtures by walking up from the working directory. */
object Fixtures {
    val dir: File by lazy {
        var d: File? = File(System.getProperty("user.dir")).absoluteFile
        while (d != null) {
            val f = File(d, "packages/contracts/fixtures")
            if (f.isDirectory) return@lazy f
            d = d.parentFile
        }
        error("packages/contracts/fixtures not found above ${System.getProperty("user.dir")}")
    }

    fun json(name: String): JsonObject = CrpJson.parse(File(dir, name).readBytes()) as JsonObject

    data class Case(val name: String, val type: String, val valid: Boolean, val message: JsonValue)

    val cases: List<Case> by lazy {
        (json("messages.json")["cases"] as JsonArray).items.map {
            val o = it as JsonObject
            Case((o["name"] as JsonString).value, (o["type"] as JsonString).value, (o["valid"] as JsonBool).value, o["message"]!!)
        }
    }

    data class Vector(
        val name: String, val method: String, val path: String, val timestamp: String,
        val body: String, val bodySha256: String, val canonical: String, val signature: String,
    )

    val signing: JsonObject by lazy { json("signing.json") }

    val vectors: List<Vector> by lazy {
        (signing["vectors"] as JsonArray).items.map {
            val o = it as JsonObject
            fun s(k: String) = (o[k] as JsonString).value
            Vector(s("name"), s("method"), s("path"), s("timestamp"), s("body"), s("bodySha256"), s("canonical"), s("signature"))
        }
    }
}
