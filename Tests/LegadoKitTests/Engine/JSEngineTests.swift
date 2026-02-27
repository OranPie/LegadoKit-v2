import Testing
import Foundation
@testable import LegadoKit

@Suite("JSEngine Tests")
struct JSEngineTests {

    @Test func evaluateString() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("'hello' + ' ' + 'world'")
        #expect(result as? String == "hello world")
    }

    @Test func evaluateNumber() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("1 + 2")
        #expect(result as? Int == 3)
    }

    @Test func evaluateFloat() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("1.5 + 2.3")
        #expect(result as? Double == 3.8)
    }

    @Test func evaluateBool() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("true")
        #expect(result as? Bool == true)
    }

    @Test func evaluateNull() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("null")
        #expect(result == nil)
    }

    @Test func evaluateUndefined() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("undefined")
        #expect(result == nil)
    }

    @Test func evaluateArray() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("[1, 2, 3]")
        let arr = result as? [Any?]
        #expect(arr?.count == 3)
    }

    @Test func evaluateObject() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("({name: 'test', value: 42})")
        let dict = result as? [String: Any?]
        #expect(dict?["name"] as? String == "test")
        #expect(dict?["value"] as? Int == 42)
    }

    @Test func evaluateWithBindings() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("x + y", bindings: ["x": 10, "y": 20])
        #expect(result as? Int == 30)
    }

    @Test func evaluateStringBinding() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("result.replace('hello', 'hi')", bindings: ["result": "hello world"])
        #expect(result as? String == "hi world")
    }

    @Test func evaluateDictionaryAnyBinding() throws {
        let engine = JSEngine()
        let result = try engine.evaluate(
            "result.item_id + ':' + result.title",
            bindings: ["result": ["item_id": "123", "title": "abc"] as [String: Any]]
        )
        #expect(result as? String == "123:abc")
    }

    @Test func evaluateNSDictionaryBinding() throws {
        let engine = JSEngine()
        let dict: NSDictionary = ["item_id": "456", "title": "def"]
        let result = try engine.evaluate(
            "result.item_id + ':' + result.title",
            bindings: ["result": dict]
        )
        #expect(result as? String == "456:def")
    }

    @Test func setAndGetGlobal() throws {
        let engine = JSEngine()
        engine.setGlobal("myVar", value: "test123")
        let result = engine.getGlobal("myVar")
        #expect(result as? String == "test123")
    }

    @Test func jsError() {
        let engine = JSEngine()
        #expect(throws: LegadoError.self) {
            _ = try engine.evaluate("undefinedFunction()")
        }
    }

    @Test func stringManipulation() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("""
            var s = 'Hello World';
            s.toLowerCase().replace('hello', 'hi')
        """)
        #expect(result as? String == "hi world")
    }

    @Test func jsonParse() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("""
            var obj = JSON.parse('{"name":"test","count":3}');
            obj.name + ':' + obj.count
        """)
        #expect(result as? String == "test:3")
    }

    @Test func regexInJs() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("""
            'Chapter 123'.match(/\\d+/)[0]
        """)
        #expect(result as? String == "123")
    }

    @Test func javaAjaxDataUrl() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("java.ajax('data:text/plain,hello')")
        #expect((result as? String)?.contains("hello") == true)
    }

    @Test func javaAjaxDataUrlWithEmbeddedOptions() throws {
        let engine = JSEngine()
        let result = try engine.evaluate("""
            java.ajax('data:;base64,5Lit5paH,{"type":"json"}')
        """)
        #expect(result as? String == "e4b8ade69687")
    }

    @Test func javaHexDecodeToStringDecodesUTF8Hex() throws {
        let engine = JSEngine()
        _ = try engine.evaluate(JSBridgePrelude.script)
        let result = try engine.evaluate("java.hexDecodeToString('e4b8ade69687')")
        #expect(result as? String == "中文")
    }
}
