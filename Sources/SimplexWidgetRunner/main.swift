import Foundation
import JavaScriptCore

func short(_ string: String, length: Int) -> String {
    String(string.prefix(length))
}

func evaluate() -> [String: Any] {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    guard input.count <= 225_000,
          let request = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
          let source = request["source"] as? String, source.utf8.count <= 32_768,
          let metrics = request["mac"] as? [String: Any],
          let context = JSContext() else {
        return ["error": "Widget-Daten konnten nicht gelesen werden."]
    }

    context.setObject(metrics, forKeyedSubscript: "mac" as NSString)
    let result = context.evaluateScript("(function () { 'use strict';\n" + source + "\n})()")
    if let exception = context.exception?.toString() { return ["error": short(exception, length: 300)] }
    guard let result, !result.isUndefined, !result.isNull else { return ["error": "Das Skript muss einen Wert zurückgeben."] }

    if result.isString || result.isNumber || result.isBoolean {
        return ["value": short(result.toString() ?? "", length: 100)]
    }
    guard result.isObject else { return ["error": "Das Ergebnis muss ein Wert oder ein Widget-Objekt sein."] }
    var output: [String: Any] = [:]
    for (key, limit) in [("value", 100), ("detail", 160), ("icon", 60), ("color", 7)] {
        guard let field = result.forProperty(key), field.isString || field.isNumber || field.isBoolean else { continue }
        output[key] = short(field.toString() ?? "", length: limit)
    }
    if let field = result.forProperty("progress"), field.isNumber {
        let progress = field.toDouble()
        if progress.isFinite { output["progress"] = min(max(progress, 0), 1) }
    }
    if let exception = context.exception?.toString() { return ["error": short(exception, length: 300)] }
    if output["value"] == nil && output["detail"] == nil && output["progress"] == nil {
        return ["error": "Das Widget-Objekt braucht value, detail oder progress."]
    }
    return output
}

let output = evaluate()
if let bytes = try? JSONSerialization.data(withJSONObject: output),
   bytes.count <= 8_192 {
    FileHandle.standardOutput.write(bytes)
}
