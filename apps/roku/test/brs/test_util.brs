sub TestUtil()
    T_Eq(CastleHex(CastleUtf8Bytes("Café — día")), "436166c3a920e280942064c3ad61", "utf8: encodes 2- and 3-byte sequences")
    T_Eq(CastleHex(CastleUtf8Bytes("😀")), "f09f9880", "utf8: combines surrogate pairs into 4 bytes")
    b = CastleUtf8Bytes("Café —")
    T_Eq(CastleUtf8Decode(b, 0, b.Count()), "Café —", "utf8: decode round trip")
    T_Eq(CastleUtf8Decode([&h61, &hC3], 0, 2), "a" + Chr(&hFFFD), "utf8: truncated sequence becomes U+FFFD")

    T_Eq(CastleBase64UrlEncode(CastleHexToBytes("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")), "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8", "base64url: encodes 32 bytes without padding")
    T_Eq(CastleHex(CastleBase64UrlDecode("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8")), "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f", "base64url: decodes the fixture secret")
    T_Eq(CastleBase64UrlEncode([&hFB, &hFF]), "-_8", "base64url: uses - and _")
    T_Eq(CastleHex(CastleBase64UrlDecode("-_8")), "fbff", "base64url: decodes - and _")
    T_Ok(CastleBase64UrlDecode("AAE=") = invalid, "base64url: rejects padding")
    T_Ok(CastleBase64UrlDecode("A") = invalid, "base64url: rejects a dangling character")

    T_Eq(CastleUriEncode("Living Room"), "Living%20Room", "uri: space is %20")
    T_Eq(CastleUriEncode("a+b&c=d/é~._-*'()!"), "a%2Bb%26c%3Dd%2F%C3%A9~._-%2A%27%28%29%21", "uri: RFC 3986 reserved and non-ASCII are escaped")
    T_Eq(CastleUriDecode("a%20b%C3%A9+%zz"), "a bé+%zz", "uri: decode keeps + and bad escapes")

    T_Eq(CastleParseDigits("1793750400000", 16), 1793750400000&, "digits: parses 13-digit ms")
    T_Ok(CastleParseDigits("12a", 16) = invalid, "digits: rejects letters")
    T_Ok(CastleParseDigits("", 16) = invalid, "digits: rejects empty")
    T_Eq(CastleParseInt("-42", 5), -42, "int: negative")

    T_Ok(CastleIsInteger(3), "types: 3 is integer")
    T_Ok(CastleIsInteger(ParseJson("1793750400000")), "types: long is integer")
    T_Ok(not CastleIsInteger(1.5), "types: 1.5 is not integer")
    T_Ok(CastleIsNumber(0.5), "types: 0.5 is a number")
    T_Ok(CastleNowMs() > 1700000000000&, "time: now is epoch ms")

    rgb = CastleColorRgb("0x8DB7FFFF")
    T_Eq(FormatJson(rgb), "[141,183,255]", "colour: token to rgb")

    T_Ok(CastleIsReceiverDeepLink({ contentId: "castle.receiver", mediaType: "shortFormVideo" }), "deep link: castle.receiver accepted")
    T_Ok(not CastleIsReceiverDeepLink({ contentId: "other" }), "deep link: other content ignored")
    T_Ok(not CastleIsReceiverDeepLink({}), "deep link: plain launch")
end sub
