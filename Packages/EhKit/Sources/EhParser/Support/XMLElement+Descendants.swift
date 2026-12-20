import Kanna

// What `.//name` finds, by walking the tree. Kanna sets up a new XPath context for every query,
// which costs more than the walk over the few dozen nodes of a list row; a list page asks
// some thousand times.
extension Kanna.XMLElement {
    /// The first descendant named `name`, in document order, whose class is exactly `className`.
    func descendant(_ name: String, class className: String? = nil) -> Kanna.XMLElement? {
        for child in children {
            if child.tagName == name, className == nil || child.className == className { return child }
            if let found = child.descendant(name, class: className) { return found }
        }
        return nil
    }

    /// The descendants named `name`, in document order.
    func descendants(_ name: String) -> [Kanna.XMLElement] {
        var found: [Kanna.XMLElement] = []
        collectDescendants(name, into: &found)
        return found
    }

    private func collectDescendants(_ name: String, into found: inout [Kanna.XMLElement]) {
        for child in children {
            if child.tagName == name { found.append(child) }
            child.collectDescendants(name, into: &found)
        }
    }
}
