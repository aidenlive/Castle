import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A minimal XML element tree built with `XMLParser`. Namespace prefixes are dropped from names
/// (`s:Envelope` → `Envelope`), which is how UPnP and ECP documents are matched in practice.
public struct XmlNode: Sendable, Hashable {
    public var name: String
    public var attributes: [String: String]
    public var children: [XmlNode]
    public var text: String

    public init(name: String, attributes: [String: String] = [:], children: [XmlNode] = [], text: String = "") {
        self.name = name; self.attributes = attributes; self.children = children; self.text = text
    }

    public static func parse(_ data: Data) -> XmlNode? {
        let builder = XmlTreeBuilder()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else { return nil }
        return root
    }

    public static func parse(_ string: String) -> XmlNode? { parse(Data(string.utf8)) }

    /// First direct child with this local name.
    public func child(_ name: String) -> XmlNode? { children.first { $0.name == name } }

    public func children(_ name: String) -> [XmlNode] { children.filter { $0.name == name } }

    /// Trimmed text of the first direct child with this name.
    public func value(_ name: String) -> String? {
        child(name).map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Depth-first search for the first element with this name, self included.
    public func first(_ name: String) -> XmlNode? {
        if self.name == name { return self }
        for c in children { if let hit = c.first(name) { return hit } }
        return nil
    }

    /// Every element with this name in the subtree.
    public func all(_ name: String) -> [XmlNode] {
        (self.name == name ? [self] : []) + children.flatMap { $0.all(name) }
    }

    static func localName(_ qualified: String) -> String {
        guard let colon = qualified.lastIndex(of: ":") else { return qualified }
        return String(qualified[qualified.index(after: colon)...])
    }
}

private final class XmlTreeBuilder: NSObject, XMLParserDelegate {
    var stack: [XmlNode] = []
    var root: XmlNode?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        var attrs: [String: String] = [:]
        for (k, v) in attributeDict { attrs[XmlNode.localName(k)] = v }
        stack.append(XmlNode(name: XmlNode.localName(elementName), attributes: attrs))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard !stack.isEmpty, let s = String(data: CDATABlock, encoding: .utf8) else { return }
        stack[stack.count - 1].text += s
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard let node = stack.popLast() else { return }
        if stack.isEmpty {
            root = node
        } else {
            stack[stack.count - 1].children.append(node)
        }
    }
}

public enum XmlEscape {
    public static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(ch)
            }
        }
        return out
    }
}
