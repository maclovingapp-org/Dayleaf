import Foundation

/// The templates and prompts a new journal starts with. People can edit or delete all of them.
public enum StarterContent {
    public static let templates: [EntryTemplate] = [
        EntryTemplate(name: "End of the day", body: """
        ## Today

        ## What went well

        ## What I would change

        ## Tomorrow
        - [ ]
        """),
        EntryTemplate(name: "Three good things", body: """
        ## Three good things
        1.
        2.
        3.
        """),
        EntryTemplate(name: "Travel day", body: """
        ## Where I am

        ## What I saw

        ## What I ate

        ## Who I met
        """),
        EntryTemplate(name: "Work notes", body: """
        ## Focus

        ## Done
        - [ ]

        ## Notes
        """),
    ]

    public static let prompts: [String] = [
        "What surprised you today?",
        "What are you looking forward to?",
        "Who made your day better, and how?",
        "What did you learn this week?",
        "Describe a moment you want to remember.",
        "What is on your mind right now?",
        "What would make tomorrow a good day?",
        "Write about a place you went today.",
        "What are you grateful for this evening?",
        "What did you notice on your way somewhere?",
    ]

    /// A prompt for a given day, so the suggestion stays the same all day and changes the next.
    public static func prompt(for day: DayKey, from prompts: [String]) -> String? {
        guard !prompts.isEmpty else { return nil }
        let seed = day.year * 372 + day.month * 31 + day.day
        return prompts[seed % prompts.count]
    }
}
