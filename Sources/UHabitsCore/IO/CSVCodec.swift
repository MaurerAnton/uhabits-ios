// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// RFC 4180 CSV quoting/parsing matching `org.isoron.platform.io.csvLine` & `parseCsvLine`.
public enum CSVCodec {
    public static func formatLine(_ fields: [String]) -> String {
        fields.map { escapeField($0) }.joined(separator: ",") + "\n"
    }

    public static func escapeField(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return field
    }

    public static func parseLine(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        current.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    current.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    result.append(current)
                    current = ""
                } else if c == "\r" {
                    // skip CR in CRLF
                } else {
                    current.append(c)
                }
            }
            i += 1
        }
        result.append(current)
        return result
    }

    public static func splitLines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }
}
