import EhModels

extension ParsedTitle {
    /// "Circle (Artist, Artist)", as the title writes it; `nil` when it names neither.
    var credit: String? {
        credit(joining: { "\($0) (\($1))" })
    }

    /// "Circle · Artist, Artist".
    var dottedCredit: String? {
        credit(joining: { "\($0) · \($1)" })
    }
}
