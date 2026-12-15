import Foundation

/// One physical key: its legend, the LED matrix cell that lights it, and where it sits on the board (key units).
struct PhysKey: Hashable {
    let label: String
    let row: Int, col: Int
    let x: Double, y: Double, w: Double, h: Double
}

/// Real key geometry for Razer full-size / TKL boards (ANSI), mapped onto the 6×22 LED matrix
/// that the keyboard firmware uses (same cell map as OpenRazer / librazermacos).
enum PhysicalLayout {
    private static func row(_ r: Int, _ y: Double, _ items: [(String, Int, Double, Double)], h: Double = 1) -> [PhysKey] {
        items.map { PhysKey(label: $0.0, row: r, col: $0.1, x: $0.2, y: y, w: $0.3, h: h) }
    }

    private static func run(_ labels: String, col: Int, x: Double, w: Double = 1) -> [(String, Int, Double, Double)] {
        labels.split(separator: " ").enumerated().map { (String($1), col + $0, x + Double($0) * w, w) }
    }

    /// Full-size ANSI board, 22.5 × 6.5 key units. Cell columns as on Huntsman / BlackWidow / Cynosa / Ornata.
    static let fullSize: [PhysKey] = {
        var k: [PhysKey] = []
        // Function row
        k += row(0, 0, [("esc", 1, 0, 1)] + run("F1 F2 F3 F4", col: 3, x: 2) + run("F5 F6 F7 F8", col: 7, x: 6.5)
                 + run("F9 F10 F11 F12", col: 11, x: 11) + run("prt scr pause", col: 15, x: 15.25))
        // Number row
        k += row(1, 1.5, run("` 1 2 3 4 5 6 7 8 9 0 - =", col: 1, x: 0) + [("⌫", 14, 13, 2)]
                 + run("ins home pgup", col: 15, x: 15.25) + run("num / * -", col: 18, x: 18.5))
        // Top letter row
        k += row(2, 2.5, [("tab", 1, 0, 1.5)] + run("Q W E R T Y U I O P [ ]", col: 2, x: 1.5) + [("\\", 14, 13.5, 1.5)]
                 + run("del end pgdn", col: 15, x: 15.25) + run("7 8 9", col: 18, x: 18.5))
        k += row(2, 2.5, [("+", 21, 21.5, 1)], h: 2)
        // Home row
        k += row(3, 3.5, [("caps", 1, 0, 1.75)] + run("A S D F G H J K L ; '", col: 2, x: 1.75) + [("enter", 14, 12.75, 2.25)]
                 + run("4 5 6", col: 18, x: 18.5))
        // Bottom letter row
        k += row(4, 4.5, [("shift", 1, 0, 2.25)] + run("Z X C V B N M , . /", col: 3, x: 2.25) + [("shift", 14, 12.25, 2.75)]
                 + [("↑", 16, 16.25, 1)] + run("1 2 3", col: 18, x: 18.5))
        k += row(4, 4.5, [("enter", 21, 21.5, 1)], h: 2)
        // Space row
        k += row(5, 5.5, [("ctrl", 1, 0, 1.25), ("win", 2, 1.25, 1.25), ("alt", 3, 2.5, 1.25), ("", 7, 3.75, 6.25),
                          ("alt", 11, 10, 1.25), ("fn", 12, 11.25, 1.25), ("menu", 13, 12.5, 1.25), ("ctrl", 14, 13.75, 1.25)]
                 + run("← ↓ →", col: 15, x: 15.25) + [("0", 19, 18.5, 2), (".", 20, 20.5, 1)])
        return k
    }()

    /// Boards with the five macro keys down the left side (cell column 0).
    static let macroNames: Set<String> = [
        "Razer BlackWidow Chroma", "Razer BlackWidow Chroma V2", "Razer BlackWidow Ultimate 2012",
        "Razer BlackWidow Ultimate 2013", "Razer BlackWidow Ultimate 2016", "Razer BlackWidow Stealth Edition",
    ]

    /// Physical keys for a keyboard matrix, or nil when the board isn't a standard full-size / TKL one.
    static func keys(rows: Int, cols: Int, macro: Bool) -> [PhysKey]? {
        guard rows == 6, cols == 22 || cols == 18 else { return nil }
        var k = cols == 18 ? fullSize.filter { $0.col < 18 } : fullSize
        if macro {
            k = k.map { PhysKey(label: $0.label, row: $0.row, col: $0.col, x: $0.x + 1.25, y: $0.y, w: $0.w, h: $0.h) }
            k += (1...5).map { PhysKey(label: "M\($0)", row: $0, col: 0, x: 0, y: Double($0) + 0.5, w: 1, h: 1) }
        }
        return k
    }

    static func size(of keys: [PhysKey]) -> (w: Double, h: Double) {
        (keys.map { $0.x + $0.w }.max() ?? 1, keys.map { $0.y + $0.h }.max() ?? 1)
    }
}
