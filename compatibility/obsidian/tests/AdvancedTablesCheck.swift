import Foundation

@main struct AdvancedTablesCheck {
  static func main() {
    let before = "\u{feff}---\r\ntitle: Test\r\ndescription: |\r\n  | Hidden | YAML |\r\n  | --- | --- |\r\n---\r\n# Steel 🧪\r\n\r\n"
    let after = "\r\n\r\n~~~md\r\n| Hidden | Code |\r\n| --- | --- |\r\n~~~\r\nFinal."
    let fixture = before + "| Metal | Load |\r\n| :----- | ---: |\r\n| Cu | 3 N |\r\n| Fe | a\\|b |" + after
    let document = AdvancedTables(fixture)
    precondition(document.tables.count == 1)
    var table = document.tables[0]
    precondition(document.applying(table, to: fixture)?.utf8.elementsEqual(fixture.utf8) == true)
    precondition(table.rowCount == 3 && table.columnCount == 2 && table.value(row: 2, column: 1) == "a|b")
    precondition(table.alignment(column: 0) == .left && table.alignment(column: 1) == .right)
    table.set("Units | value", row: 1, column: 1)
    table.addColumn(at: 1)
    precondition(table.value(row: 1, column: 2) == "Units | value")
    table.set("Area", row: 0, column: 1)
    table.set("2 mm²", row: 1, column: 1)
    table.align(.center, column: 1)
    table.addRow()
    table.set("Al", row: 3, column: 0)
    table.set("Pressure ", row: 3, column: 1)
    precondition(table.value(row: 3, column: 1) == "Pressure ")
    table.set(#"back\|slash"#, row: 3, column: 1)
    table.set("A\nB", row: 3, column: 2)
    let expected = before + "| Metal | Area | Load |\r\n| :----- | :---: | ---: |\r\n| Cu | 2 mm² | Units \\| value |\r\n| Fe |  | a\\|b |\r\n| Al | back\\\\\\|slash | A<br>B |" + after
    guard let result = document.applying(table, to: fixture) else { preconditionFailure("Apply failed") }
    let rebuilt = AdvancedTables(result).tables[0]
    precondition(rebuilt.columnCount == 3 && rebuilt.rowCount == 4)
    precondition(rebuilt.value(row: 3, column: 1) == #"back\|slash"#)
    precondition(rebuilt.value(row: 3, column: 2) == "A<br>B")
    precondition(result.hasPrefix(before) && result.hasSuffix(after))
    precondition(result.contains("| :----- | :---: | ---: |") && result.contains("| Fe |  | a\\|b |"))
    precondition(result.utf8.elementsEqual(expected.utf8))
    precondition(document.applying(table, to: fixture + " external edit") == nil)
    let layouts = AdvancedTables("A|B\n:---|---:\none|two\n\n<!--\n| hidden | x |\n| --- | --- |\n-->\n\n    | hidden | code |\n    | --- | --- |\n\n| Name |\n| :---: |")
    precondition(layouts.tables.count == 2)
    var compact = layouts.tables[0]
    compact.set("tail\\", row: 1, column: 0)
    let updated = layouts.applying(compact, to: layouts.source)!
    precondition(AdvancedTables(updated).tables[0].value(row: 1, column: 0) == "tail\\")
    let boundary = AdvancedTables("| Metal | Area |\n| --- | --- |\n| Cu | 1 |\n## Strength | notes\n- Do A | B")
    var bounded = boundary.tables[0]
    precondition(bounded.rowCount == 2)
    bounded.addColumn(at: 1)
    precondition(boundary.applying(bounded, to: boundary.source)!.hasSuffix("## Strength | notes\n- Do A | B"))
    let noTable = AdvancedTables("A short note\r\n")
    let fresh = noTable.applying(noTable.newTable(), to: noTable.source)!
    precondition(fresh == "A short note\r\n\r\n| Column 1 | Column 2 |\r\n| --- | --- |\r\n|  |  |\r\n")
    precondition(AdvancedTables(fresh).tables.count == 1)
    print("PASS table-editor-obsidian: edit cells, insert columns and rows, alignment, escaping, frontmatter, fences, CRLF, multiple tables, new table and stale draft")
  }
}
