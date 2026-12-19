import Foundation

// The rule that a teaching mode refuses in code, whatever the AI writes, comes from Freefall's Guide mode
// (src/freefall/commands.py, app/Sources/FreefallClient/Executor.swift). MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.

/// Show-only mode: Slipstream explains, points and draws. The user does every click and key.
public enum ShowOnly {
    public static let refusal = "Show-only mode is on, so I only point. Turn it off in the menu to let me do it"
    /// Looking is all that runs. Anything new is refused until it is listed as reading only.
    public static func allows(_ a: Action) -> Bool { a.isReadOnly }
    /// Rules that click by themselves are refused; those that only tell or draw may stay.
    public static func allows(_ r: Rule) -> Bool {
        switch r {
        case .chase: return false
        case .appears(_, let say): return say != nil
        default: return true
        }
    }
    static let tools: Set<String> = ["zoom", "read_page", "read_links", "finish", "show", "write_on_screen", "draw_picture", "draw_on_screen", "watch"]
    public static func offers(tool: String) -> Bool { tools.contains(tool) }
    /// Added to both prompts while the mode is on.
    public static let note = "\n\nShow-only mode is on. You never operate the Mac: opening, pressing, typing, scrolling, keys and files are all refused. Whatever is asked, teach it: say in plain words what to do, then point at the first thing to use with show, by its exact name, at most three things in order. The user does it and you go on from there. If it is not on screen, say where to look. A plain question just gets its answer."
}
