package jp.signlink.blowmagic

/**
 * No.025-B: the GLB JSON chunk is parsed here instead of through `org.json`, so the importer's
 * profile can be exercised on a plain JVM (tests/custom_import/main.kt) exactly as the app runs
 * it. It is a small recursive-descent reader: objects become [Map], arrays [List], numbers
 * [Double], plus [String], [Boolean] and null. Anything that is not well-formed JSON throws.
 */
internal object CustomJson {
    fun parse(text: String): Any? {
        val reader = Reader(text)
        val value = reader.value()
        reader.skipWhitespace()
        require(reader.done()) { "trailing content" }
        return value
    }

    fun parseObject(text: String): Map<String, Any?>? = runCatching {
        parse(text) as? Map<String, Any?>
    }.getOrNull()

    private class Reader(val text: String) {
        var index = 0
        fun done() = index >= text.length
        fun skipWhitespace() {
            while (index < text.length) {
                when (text[index]) {
                    ' ', '\t', '\n', '\r' -> index++
                    else -> return
                }
            }
        }
        fun expect(c: Char) {
            require(index < text.length && text[index] == c) { "expected $c at $index" }
            index++
        }
        fun value(): Any? {
            skipWhitespace()
            require(!done()) { "unexpected end" }
            return when (val c = text[index]) {
                '{' -> obj()
                '[' -> list()
                '"' -> string()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", null)
                else -> if (c == '-' || c in '0'..'9') number() else throw IllegalArgumentException("bad value at $index")
            }
        }
        fun literal(word: String, result: Any?): Any? {
            require(text.startsWith(word, index)) { "bad literal at $index" }
            index += word.length
            return result
        }
        fun obj(): Map<String, Any?> {
            expect('{'); skipWhitespace()
            val out = LinkedHashMap<String, Any?>()
            if (index < text.length && text[index] == '}') { index++; return out }
            while (true) {
                skipWhitespace()
                val key = string()
                skipWhitespace(); expect(':')
                out[key] = value()
                skipWhitespace()
                if (index < text.length && text[index] == ',') { index++; continue }
                expect('}'); return out
            }
        }
        fun list(): List<Any?> {
            expect('['); skipWhitespace()
            val out = ArrayList<Any?>()
            if (index < text.length && text[index] == ']') { index++; return out }
            while (true) {
                out.add(value())
                skipWhitespace()
                if (index < text.length && text[index] == ',') { index++; continue }
                expect(']'); return out
            }
        }
        fun string(): String {
            expect('"')
            val builder = StringBuilder()
            while (true) {
                require(index < text.length) { "unterminated string" }
                when (val c = text[index++]) {
                    '"' -> return builder.toString()
                    '\\' -> {
                        require(index < text.length) { "unterminated escape" }
                        when (val escape = text[index++]) {
                            '"' -> builder.append('"')
                            '\\' -> builder.append('\\')
                            '/' -> builder.append('/')
                            'b' -> builder.append('\b')
                            'f' -> builder.append('\u000C')
                            'n' -> builder.append('\n')
                            'r' -> builder.append('\r')
                            't' -> builder.append('\t')
                            'u' -> {
                                require(index + 4 <= text.length) { "short unicode escape" }
                                builder.append(text.substring(index, index + 4).toInt(16).toChar())
                                index += 4
                            }
                            else -> throw IllegalArgumentException("bad escape \\$escape")
                        }
                    }
                    else -> builder.append(c)
                }
            }
        }
        fun number(): Double {
            val start = index
            if (text[index] == '-') index++
            while (index < text.length && (text[index] in '0'..'9')) index++
            if (index < text.length && text[index] == '.') {
                index++
                while (index < text.length && text[index] in '0'..'9') index++
            }
            if (index < text.length && (text[index] == 'e' || text[index] == 'E')) {
                index++
                if (index < text.length && (text[index] == '+' || text[index] == '-')) index++
                while (index < text.length && text[index] in '0'..'9') index++
            }
            return text.substring(start, index).toDouble()
        }
    }
}
