import Foundation
import XCTest
@testable import SemiUtils

final class TemplateEditorTests: XCTestCase {
    private var templates: [URL] {
        get throws {
            try FileManager.default.contentsOfDirectory(at: Bundle.main.resourceURL!.appendingPathComponent("Templates"),
                                                        includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        }
    }

    @MainActor func testEveryBuiltinIsByteIdenticalAfterOpeningAndSaving() throws {
        let files = try templates
        XCTAssertEqual(files.count, 8)
        for file in files {
            let original = try Data(contentsOf: file)
            let draft = try TemplateEditorDraft(data: original)
            XCTAssertEqual(try draft.dataForSaving(), original, file.lastPathComponent)
            // 普通控件对同一个值的重复赋值也不能填默认值或重编码。
            let path: TemplatePath = [.key("name")]
            draft.set(draft.value(path), at: path)
            XCTAssertEqual(try draft.dataForSaving(), original, file.lastPathComponent)
        }
    }

    @MainActor func testOneOptionEditChangesOnlyThatLeafInEveryBuiltin() throws {
        let files = try templates
        XCTAssertEqual(files.count, 8)
        for file in files {
            let draft = try TemplateEditorDraft(data: Data(contentsOf: file))
            var before = leaves(draft.root)
            let selected = try XCTUnwrap(before.keys.sorted { $0.description < $1.description }.first { path in
                guard path.first == .key("nodes"), let last = path.last else { return false }
                // Logo 居中模板沿用默认颜色，选择它实际保存的 Logo 参数。
                return [.key("color"), .key("shadow_color"), .key("delimiter_color"), .key("center_logo")].contains(last)
                    && draft.value(path)?.string != nil
            }, file.lastPathComponent)
            let replacement = TemplateJSON.string(selected.last == .key("center_logo") ? "sony.png" : "#12345678")
            XCTAssertNotEqual(draft.value(selected)?.serialized, replacement.serialized, file.lastPathComponent)
            XCTAssertTrue(draft.set(replacement, at: selected), file.lastPathComponent)
            before[selected] = replacement.serialized
            let saved = try draft.dataForSaving()
            XCTAssertEqual(leaves(try TemplateJSON(data: saved)), before, file.lastPathComponent)
            XCTAssertNoThrow(try TemplateDocument.decode(saved))
        }
    }

    func testAllProcessorAndBuiltinFieldsHaveVisualMappings() throws {
        XCTAssertEqual(Set(Processor.allCases.map(\.rawValue)), Set(TemplateEditorSchema.nodeFields.keys))
        let files = try templates
        for file in files {
            let root = try TemplateJSON(data: Data(contentsOf: file))
            for node in root["nodes"]!.elements! { try verifyFields(node) }
        }
        guard case .choice(let concat)? = TemplateEditorSchema.field("direction", processor: "concat")?.kind,
              case .choice(let gradient)? = TemplateEditorSchema.field("direction", processor: "gradient_color")?.kind else {
            return XCTFail("方向必须使用选项控件。")
        }
        XCTAssertEqual(concat, ["horizontal", "vertical"])
        XCTAssertEqual(gradient, ["horizontal", "vertical", "diagonal", "radial"])
    }

    func testJSONEscapesWhitespaceAndIntegerPrecisionArePreserved() throws {
        let text = " \n" + #"{"name":"old","unknown":"\u4e2d\n","values":[9223372036854775807,-0.00,1E+20,false,null]}"# + "\r\n"
        var json = try TemplateJSON(data: Data(text.utf8))
        XCTAssertEqual(json.data, Data(text.utf8))
        let originalUnknown = json["unknown"]?.serialized
        let originalNumbers = json["values"]?.serialized
        let replacement = "引号\"，斜杠\\，换行\n与控制符\u{0000}"
        try json.set(.string(replacement), at: [.key("name")])
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: json.data) as? [String: Any])
        XCTAssertEqual(decoded["name"] as? String, replacement)
        XCTAssertEqual(json["unknown"]?.serialized, originalUnknown)
        XCTAssertEqual(json["values"]?.serialized, originalNumbers)
        XCTAssertEqual(json["values"]?.elements?.first?.integer, Int.max)
        XCTAssertTrue(TemplateJSON.validNumber(String(Int.max), integer: true))
        XCTAssertFalse(TemplateJSON.validNumber("01"))
        XCTAssertFalse(TemplateJSON.validNumber("NaN"))
    }

    func testWritingSameDecodedStringKeepsEscapesAndDuplicateKeysAreNotAmbiguous() throws {
        let data = Data(#"{ "name":"\u4e2d\/文", "extension":{"x":1,"x":2} }"#.utf8)
        var json = try TemplateJSON(data: data)
        try json.set(.string("中/文"), at: [.key("name")])
        XCTAssertEqual(json.data, data)
        XCTAssertThrowsError(try json.set(.number("3"), at: [.key("extension"), .key("x")]))
        XCTAssertEqual(json.data, data, "重复键必须原样保留，不能猜测哪个键生效。")
        try json.set(.string("新名称"), at: [.key("name")])
        XCTAssertEqual(json["extension"]?.serialized, #"{"x":1,"x":2}"#)
    }

    func testJSONParserRejectsMalformedContainersTokensAndStrings() throws {
        let invalid = ["", " ", "{", "[", "[1,]", #"{"a":1,}"#, "[1 2]", #"{"a" 1}"#,
                       #"{"a":1 "b":2}"#, "true false", "01", "+1", ".5", "1.", "1e+", "NaN", "Infinity",
                       #""\q""#, #""\uZZZZ""#, "\"raw\nnewline\""]
        for text in invalid {
            XCTAssertThrowsError(try TemplateJSON(data: Data(text.utf8)), text)
        }
        for text in ["{}", "[]", "true", "null", "-0", "1.25e-9", #"{"a": [null, true, {}, []]}"#] {
            XCTAssertEqual(try TemplateJSON(data: Data(text.utf8)).data, Data(text.utf8))
        }
    }

    @MainActor func testUnknownNumbersAreNotLimitedToFloatingPointRange() throws {
        let text = #"{"schema_version":1,"id":"huge","name":"大数","extension":[1e400,-1e-400,12345678901234567890123456789012345678901234567890],"nodes":[]}"#
        let draft = try TemplateEditorDraft(data: Data(text.utf8))
        let original = draft.root["extension"]?.serialized
        XCTAssertEqual(try draft.dataForSaving(), Data(text.utf8))
        draft.set(.string("新名称"), at: [.key("name")])
        XCTAssertEqual(try TemplateJSON(data: draft.dataForSaving())["extension"]?.serialized, original)
    }

    @MainActor func testIntegerSteppingIsExactAndOverflowLeavesValueUntouched() throws {
        let draft = try TemplateEditorDraft(data: Data(#"{"schema_version":1,"id":"step","name":"整数","nodes":[{"processor_name":"alignment","weights":[9007199254740993,9223372036854775807]}]}"#.utf8))
        let path: TemplatePath = [.key("nodes"), .index(0), .key("weights")]
        draft.stepNumber(at: path + [.index(0)], by: 1, integer: true)
        XCTAssertEqual(draft.value(path + [.index(0)])?.number, "9007199254740994")
        draft.stepNumber(at: path + [.index(0)], by: -1, integer: true)
        XCTAssertEqual(draft.value(path + [.index(0)])?.number, "9007199254740993")
        let before = draft.root.data
        draft.stepNumber(at: path + [.index(1)], by: 1, integer: true)
        XCTAssertNotNil(draft.error)
        XCTAssertEqual(draft.root.data, before)
    }

    @MainActor func testScientificIntegerInputsNeverRoundThroughDouble() throws {
        let exact: [(String, Int)] = [("9.007199254740993e15", 9007199254740993),
                                     ("9.223372036854775807e18", Int.max),
                                     ("-9.223372036854775808e18", Int.min), ("1.00e2", 100), ("-0.00e5", 0)]
        for (token, integer) in exact {
            XCTAssertEqual(TemplateJSON.number(token).integer, integer, token)
            XCTAssertTrue(TemplateJSON.validNumber(token, integer: true), token)
        }
        for token in ["9007199254740992.1", "9007199254740993.00000000000000001", "1e-400", "9223372036854775808"] {
            XCTAssertNil(TemplateJSON.number(token).integer, token)
            XCTAssertFalse(TemplateJSON.validNumber(token, integer: true), token)
        }
        let draft = try TemplateEditorDraft(data: Data(#"{"schema_version":1,"id":"exact","name":"精确整数","nodes":[]}"#.utf8))
        let path: TemplatePath = [.key("extension")]
        draft.setNumber("9.007199254740993e15", at: path, integer: true)
        draft.stepNumber(at: path, by: 1, integer: true)
        XCTAssertEqual(draft.value(path)?.number, "9007199254740994")
        let before = draft.root.data
        draft.setNumber("9007199254740992.1", at: path, integer: true)
        XCTAssertFalse(draft.canSave)
        XCTAssertEqual(draft.root.data, before)
    }

    func testDecimalComparisonNeverRoundsAwayCustomChanges() throws {
        let equal: [(String, String)] = [("0.9", "9e-1"), ("100.00", "1e2"), ("-0.0", "0")]
        for (a, b) in equal { XCTAssertEqual(TemplateJSONNumber(a), TemplateJSONNumber(b)) }
        let distinct: [(String, String)] = [
            ("0.9", "0.9000000000000000000000000000000000000000000000000001"),
            ("1", "1.0000000000000000000000000000000000000000000000000001"),
            ("0", "1e-400"), ("9007199254740992", "9007199254740993")
        ]
        for (a, b) in distinct { XCTAssertNotEqual(TemplateJSONNumber(a), TemplateJSONNumber(b)) }
        for token in ["1e999999999999999999999", "-1e-999999999999999999999"] {
            XCTAssertNil(TemplateJSONNumber(token))
            XCTAssertEqual(try TemplateJSON(data: Data(token.utf8)).serialized, token)
        }
    }

    @MainActor func testMismatchedStoredIDsCannotShadowAnotherTemplate() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let builtin = temporary.appendingPathComponent("Builtin"), saved = temporary.appendingPathComponent("Saved")
        try FileManager.default.createDirectory(at: builtin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        let factory = Data(#"{"schema_version":1,"id":"one","name":"正确模板","nodes":[]}"#.utf8)
        let mismatched = Data(#"{"schema_version":1,"id":"two","name":"错误覆盖","nodes":[]}"#.utf8)
        try factory.write(to: builtin.appendingPathComponent("one.json"))
        try mismatched.write(to: saved.appendingPathComponent("one.json"))
        try factory.write(to: saved.appendingPathComponent("duplicate.json"))
        let store = TemplateStore(directory: saved, builtinDirectory: builtin)
        XCTAssertNotNil(store.error)
        XCTAssertEqual(store.templates.map(\.id), ["one"])
        XCTAssertEqual(try store.editingData(for: XCTUnwrap(store.template(id: "one"))), factory)
        XCTAssertEqual(try Data(contentsOf: saved.appendingPathComponent("one.json")), mismatched)
    }

    @MainActor func testSelectedPhotoIndexAllowsIncompleteInputWithoutSavingStaleValue() throws {
        let draft = try TemplateEditorDraft(data: Data(#"{"schema_version":1,"id":"source","name":"来源","nodes":[{"processor_name":"image","sources":["selected:12"]}]}"#.utf8))
        let path: TemplatePath = [.key("nodes"), .index(0), .key("sources"), .index(0)]
        let before = draft.root.data
        for invalid in ["", "-1", "1.5", "999999999999999999999999"] {
            draft.setSelectedSourceIndex(invalid, at: path)
            XCTAssertFalse(draft.canSave)
            XCTAssertEqual(draft.numberText[path], invalid)
            XCTAssertEqual(draft.root.data, before)
            XCTAssertThrowsError(try draft.dataForSaving())
        }
        draft.setSelectedSourceIndex("3", at: path)
        XCTAssertTrue(draft.canSave)
        XCTAssertEqual(draft.value(path)?.string, "selected:3")
        draft.setSelectedSourceIndex("", at: path)
        draft.set(.string("source"), at: path)
        XCTAssertTrue(draft.canSave, "切换来源应清理该行的输入错误。")
        XCTAssertNil(draft.numberText[path])
    }

    @MainActor func testRequiredListsCannotBeDeletedToEmptyAndCopyCanRepairName() throws {
        let draft = try TemplateEditorDraft(data: Data(#"{"schema_version":1,"id":"list","name":"分段","nodes":[{"processor_name":"multi_rich_text","text_segments":[{"text":"a"}]}]}"#.utf8))
        let path: TemplatePath = [.key("nodes"), .index(0), .key("text_segments")]
        let before = draft.root.data
        draft.editArray(at: path, deleting: IndexSet(integer: 0), minimumCount: 1)
        XCTAssertNotNil(draft.error)
        XCTAssertEqual(draft.root.data, before)
        draft.append(.object([("text", .string("b"))]), at: path)
        draft.editArray(at: path, deleting: IndexSet(integer: 0), minimumCount: 1)
        XCTAssertEqual(draft.value(path)?.elements?.count, 1)
        XCTAssertEqual(draft.value(path)?.elements?.first?["text"]?.string, "b")
        draft.set(.string(""), at: [.key("name")])
        XCTAssertThrowsError(try draft.dataForSaving())
        XCTAssertEqual(try TemplateDocument.decode(draft.copyData(name: "新模板", blank: false)).name, "新模板")
        XCTAssertEqual(try TemplateDocument.decode(draft.copyData(name: "空白", blank: true)).nodes.count, 0)
    }

    @MainActor func testEffectStatusUsesNullFallbackAndRadiusSignWithoutTreatingNegativeMarginAsOff() throws {
        let draft = try TemplateEditorDraft(data: Data(#"{"schema_version":1,"id":"sign","name":"效果","nodes":[{"processor_name":"blur","blur_radius":null},{"processor_name":"shadow","shadow_radius":-1},{"processor_name":"rounded_corner","border_radius":{"min":[0,{"vw":-2}]}},{"processor_name":"margin","left_margin":{"min":[0,{"vh":-1}]},"right_margin":null}]}"#.utf8))
        for (index, processor, enabled) in [(0, "blur", true), (1, "shadow", false), (2, "rounded_corner", false), (3, "margin", true)] {
            XCTAssertEqual(draft.effectIsEnabled(at: [.key("nodes"), .index(index)], keys: TemplateEditorSchema.effectFields[processor]!), enabled)
        }
        let path: TemplatePath = [.key("nodes"), .index(0)]
        draft.setEffectEnabled(false, at: path, keys: ["blur_radius"])
        draft.setEffectEnabled(true, at: path, keys: ["blur_radius"])
        XCTAssertEqual(draft.value(path + [.key("blur_radius")])?.serialized, "null")
    }

    @MainActor func testAmbiguousEffectAndNumberEditsFailAtomically() throws {
        let text = #"{"schema_version":1,"id":"duplicates","name":"重复属性","nodes":[{"processor_name":"margin","left_margin":12,"right_margin":10,"right_margin":20},{"processor_name":"blur","blur_radius":3,"blur_radius":4}]}"#
        let draft = try TemplateEditorDraft(data: Data(text.utf8))
        let before = draft.root.data
        XCTAssertFalse(draft.setEffectEnabled(false, at: [.key("nodes"), .index(0)], keys: TemplateEditorSchema.effectFields["margin"]!))
        XCTAssertEqual(draft.root.data, before, "不能只改一半边距。")
        XCTAssertNotNil(draft.error)
        let radius: TemplatePath = [.key("nodes"), .index(1), .key("blur_radius")]
        draft.setNumber("9", at: radius)
        XCTAssertEqual(draft.root.data, before)
        XCTAssertNil(draft.numberText[radius], "修改失败后不能显示一个未写入的数值。")
    }

    @MainActor func testUnknownValuesNumericTokensAndExplicitNullSurviveEditing() throws {
        let text = #"{"schema_version":1,"id":"lossless","name":"示例","extension":{"huge":9007199254740993,"decimal":1.2300e+04,"null":null,"list":[true,"\u4e2d",2.0]},"nodes":[{"processor_name":"rich_text","text":"hello","color":null,"custom":{"enabled":false,"ratio":-0.0},"font_path":null,"text_segments":[{"text":"a","height":27.00,"custom":[null,1e-8]}]}]}"#
        let draft = try TemplateEditorDraft(data: Data(text.utf8))
        XCTAssertEqual(try draft.dataForSaving(), Data(text.utf8))
        let before = leaves(draft.root)
        draft.set(.string("新名称"), at: [.key("name")])
        var expected = before
        expected[[.key("name")]] = "\"新名称\""
        XCTAssertEqual(leaves(try TemplateJSON(data: draft.dataForSaving())), expected)
        let copy = try TemplateJSON(data: draft.copyData(name: "另存", blank: false))
        XCTAssertEqual(copy["extension"]?.serialized, draft.root["extension"]?.serialized)
        XCTAssertEqual(copy["nodes"]?.serialized, draft.root["nodes"]?.serialized)
        let blank = try TemplateJSON(data: draft.copyData(name: "空白", blank: true))
        XCTAssertEqual(blank["nodes"]?.elements?.count, 0)
        XCTAssertEqual(blank["extension"]?.serialized, draft.root["extension"]?.serialized)
    }

    @MainActor func testPersistencePreservesUnknownFieldsAndRawBytesAfterReload() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let builtin = temporary.appendingPathComponent("Builtin")
        let saved = temporary.appendingPathComponent("Saved")
        try FileManager.default.createDirectory(at: builtin, withIntermediateDirectories: true)
        let bytes = Data(#"{ "schema_version":1, "id":"persist", "name":"存储", "unknown":[1.00,null,true], "nodes":[] }"#.utf8)
        try bytes.write(to: builtin.appendingPathComponent("persist.json"))
        let store = TemplateStore(directory: saved, builtinDirectory: builtin)
        let document = try XCTUnwrap(store.template(id: "persist"))
        XCTAssertEqual(try store.editingData(for: document), bytes)
        let draft = try TemplateEditorDraft(data: store.editingData(for: document))
        _ = try store.save(json: String(decoding: draft.dataForSaving(), as: UTF8.self), existingID: document.id)
        XCTAssertEqual(try Data(contentsOf: saved.appendingPathComponent("persist.json")), bytes)
        let reloaded = TemplateStore(directory: saved, builtinDirectory: builtin)
        XCTAssertEqual(try reloaded.editingData(for: XCTUnwrap(reloaded.template(id: "persist"))), bytes)
    }

    @MainActor func testEffectOffOnRestoresMissingUnitsAndUnknownProperties() throws {
        let data = Data(#"{"schema_version":1,"id":"effect","name":"效果","nodes":[{"processor_name":"shadow","shadow_color":"black","extra":true},{"processor_name":"margin","left_margin":{"min":[{"vh":2.00},{"vw":3e0}]},"extra":null}]}"#.utf8)
        let draft = try TemplateEditorDraft(data: data)
        let original = leaves(draft.root)
        for (index, processor) in ["shadow", "margin"].enumerated() {
            let path: TemplatePath = [.key("nodes"), .index(index)]
            let keys = TemplateEditorSchema.effectFields[processor]!
            XCTAssertTrue(draft.effectIsEnabled(at: path, keys: keys))
            draft.setEffectEnabled(true, at: path, keys: keys)
            draft.setEffectEnabled(false, at: path, keys: keys)
            XCTAssertFalse(draft.effectIsEnabled(at: path, keys: keys))
            draft.setEffectEnabled(true, at: path, keys: keys)
            XCTAssertTrue(draft.effectIsEnabled(at: path, keys: keys))
        }
        XCTAssertEqual(leaves(draft.root), original)
        XCTAssertNoThrow(try draft.dataForSaving())
    }

    @MainActor func testNodeOrderingRemapsReferencesAndRejectsBrokenGraphsAtomically() throws {
        let text = #"{"schema_version":1,"id":"graph","name":"顺序","nodes":[{"processor_name":"rich_text","text":"A"},{"processor_name":"rich_text","text":"B"},{"processor_name":"alignment","select":[1,2],"future":null}]}"#
        let draft = try TemplateEditorDraft(data: Data(text.utf8))
        try draft.reorderNodes([0, 1, 2])
        XCTAssertEqual(draft.root.data, Data(text.utf8), "相同顺序不应重写数组。")
        try draft.reorderNodes([1, 0, 2])
        XCTAssertEqual(draft.nodes[0]["text"]?.string, "B")
        XCTAssertEqual(draft.nodes[2]["select"]?.elements?.compactMap(\.integer), [2, 1])
        XCTAssertEqual(draft.nodes[2]["future"]?.serialized, "null")
        let before = draft.root.data
        XCTAssertThrowsError(try draft.reorderNodes([0, 2]))
        XCTAssertEqual(draft.root.data, before)
        XCTAssertThrowsError(try draft.reorderNodes([2, 0, 1]))
        XCTAssertEqual(draft.root.data, before)
        draft.appendNode(.blur)
        XCTAssertEqual(draft.nodes.count, 4)
        try draft.reorderNodes([0, 1, 2])
        XCTAssertEqual(draft.nodes.count, 3)
    }

    @MainActor func testInvalidNumberCannotBeSilentlySavedAndResetUnblocksSave() throws {
        let draft = try TemplateEditorDraft(data: Data(#"{"schema_version":1,"id":"n","name":"数值","nodes":[{"processor_name":"blur","blur_radius":4.00}]}"#.utf8))
        let path: TemplatePath = [.key("nodes"), .index(0), .key("blur_radius")]
        draft.setNumber("-", at: path)
        XCTAssertFalse(draft.canSave)
        XCTAssertThrowsError(try draft.dataForSaving())
        XCTAssertEqual(draft.value(path)?.number, "4.00")
        draft.set(nil, at: path)
        XCTAssertTrue(draft.canSave)
        XCTAssertNoThrow(try draft.dataForSaving())
        draft.setNumber("2.50e0", at: path)
        XCTAssertEqual(draft.value(path)?.number, "2.50e0")
    }

    @MainActor func testAdvancedEditorUsesExistingValidationAndLeavesDraftUntouchedOnError() throws {
        let data = Data(#"{"schema_version":1,"id":"advanced","name":"高级","nodes":[]}"#.utf8)
        let draft = try TemplateEditorDraft(data: data)
        XCTAssertThrowsError(try draft.replaceFromAdvanced("{}"))
        XCTAssertEqual(draft.root.data, data)
        XCTAssertThrowsError(try draft.replaceFromAdvanced(#"{"schema_version":1,"id":"advanced","name":"高级","nodes":[{"processor_name":"unknown_future"}]}"#))
        XCTAssertEqual(draft.root.data, data)
        try draft.replaceFromAdvanced(String(decoding: data, as: UTF8.self))
        XCTAssertEqual(try draft.dataForSaving(), data)
    }

    private func verifyFields(_ node: TemplateJSON) throws {
        let processor = try XCTUnwrap(node["processor_name"]?.string)
        let allowed = Set((TemplateEditorSchema.nodeFields[processor] ?? []) + ["processor_name", "select", "sources", "blocks", "text_segments"])
        for member in node.members ?? [] { XCTAssertTrue(allowed.contains(member.key), "\(processor).\(member.key) 没有表单映射") }
        for block in node["blocks"]?.members ?? [] { try verifyFields(block.value) }
        for segment in node["text_segments"]?.elements ?? [] {
            for member in segment.members ?? [] { XCTAssertTrue(TemplateEditorSchema.segmentFields.contains(member.key), member.key) }
        }
    }

    private func leaves(_ value: TemplateJSON, path: TemplatePath = []) -> [TemplatePath: String] {
        switch value.value {
        case .object(let members) where !members.isEmpty:
            return members.reduce(into: [:]) { result, member in
                result.merge(leaves(member.value, path: path + [.key(member.key)])) { old, _ in old }
            }
        case .array(let elements) where !elements.isEmpty:
            return elements.enumerated().reduce(into: [:]) { result, item in
                result.merge(leaves(item.element, path: path + [.index(item.offset)])) { old, _ in old }
            }
        default: return [path: value.serialized]
        }
    }
}
