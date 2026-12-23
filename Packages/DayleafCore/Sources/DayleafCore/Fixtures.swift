import Foundation

/// Generated sample journals for tests, screenshots and the Debug fixture mode. Never used with real data.
public enum Fixtures {
    public static let passphrase = "pressed leaves in a notebook"

    /// A small, repeatable random generator so fixtures are the same every run.
    public struct SeededGenerator: RandomNumberGenerator, Sendable {
        var state: UInt64
        public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
        public mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    public static func contents() -> LibraryContents {
        let personal = Journal(id: UUID(uuidString: "6E1B0A52-1C1E-4E0B-9A54-0D7A3E5D0001")!, name: "Personal", color: .leaf)
        let work = Journal(id: UUID(uuidString: "6E1B0A52-1C1E-4E0B-9A54-0D7A3E5D0002")!, name: "Work", color: .river)
        let travel = Journal(id: UUID(uuidString: "6E1B0A52-1C1E-4E0B-9A54-0D7A3E5D0003")!, name: "Travel", color: .clay)
        return LibraryContents(journals: [personal, work, travel], templates: StarterContent.templates,
                               prompts: StarterContent.prompts, defaultJournalID: personal.id)
    }

    static let openings = [
        "Woke before the alarm and watched the light come up over the roofs.",
        "A slow morning. Coffee on the step while the street was still quiet.",
        "Rain all day, the good kind that makes the house feel smaller and warmer.",
        "Walked the long way to the station and noticed the plane trees are turning.",
        "The market was busy, and the woman at the bread stall remembered my name.",
        "Spent the afternoon repotting the fig, which has outgrown its corner again.",
        "Long call with Mum. She is planning the garden for spring already.",
        "Finally finished the book I started in August.",
        "Cycled out to the reservoir and sat by the water for an hour.",
        "Cooked the lentil soup from the old recipe card, and it tasted like home.",
    ]

    static let middles = [
        "I keep thinking about how little I need to feel **settled**: a clean desk, a window, a walk.",
        "Note to self: *say yes to fewer things* and do them properly.",
        "There was a moment on the bridge where the whole river turned silver.",
        "Talked with Sam about moving the studio. We both want more light and less noise.",
        "I wrote three pages in the morning and threw away two. The third one is good.",
        "The new route home is ten minutes longer and much better.",
        "Read an essay on [pressed flowers](https://en.wikipedia.org/wiki/Pressed_flower_craft) and want to try it with the ferns.",
        "It is strange how a smell can carry a whole summer with it.",
    ]

    static let lists = [
        "- [x] Post the birthday card\n- [ ] Return the library books\n- [ ] Book the dentist",
        "1. Finish the draft\n2. Send it to Priya\n3. Take the evening off",
        "- figs\n- walnuts\n- the sharp cheese from the corner shop",
        "> The days are long, but the years are short.",
    ]

    static let workNotes = [
        "## Focus\nShip the onboarding copy and review the new icons.\n\n## Done\n- [x] Planning meeting\n- [x] Replied to the printer\n- [ ] Budget for next quarter",
        "Retro went well. We agreed to keep Fridays free of meetings and to write things down **before** we discuss them.",
        "Long design review. The *quiet* version of the layout won, which I am glad about.",
    ]

    static let travelNotes = [
        "## Where I am\nA small guesthouse above the harbour. The room smells of salt and old wood.\n\n## What I ate\nGrilled sardines, tomatoes, bread warm from the oven.",
        "Took the early ferry. Dolphins for a minute, then fog.",
        "Lost my way in the old town and found the best bookshop of the trip.",
    ]

    static let tagPool = ["family", "garden", "reading", "walks", "cooking", "ideas", "health", "friends"]

    /// Entries across about three years ending on `endDay`, in the fixture journals.
    /// `photo` makes image bytes for an index (the app draws real images; tests can pass tiny data).
    public static func entries(count: Int, endDay: DayKey = .today, seed: UInt64 = 7,
                               photoEvery: Int = 6) -> [(entry: Entry, photos: [(AttachmentInfo, Int)])] {
        var rng = SeededGenerator(seed: seed)
        let contents = contents()
        let personal = contents.journals[0].id
        let work = contents.journals[1].id
        let travel = contents.journals[2].id
        var result: [(Entry, [(AttachmentInfo, Int)])] = []
        let span = max(30, min(3 * 365, count * 2))
        var photoIndex = 0
        for i in 0..<count {
            let back = Int.random(in: 0..<span, using: &rng)
            var day = endDay.adding(days: -back)
            // Always something for "On this day": the same date one and two years earlier.
            if i == 1 || i == 2 {
                day = DayKey(year: endDay.year - i, month: endDay.month, day: min(endDay.day, 28))
                if endDay.day <= 28 { day.day = endDay.day }
            }
            let hour = Int.random(in: 7..<23, using: &rng)
            let minute = Int.random(in: 0..<60, using: &rng)
            let created = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                                                     hour: hour, minute: minute)) ?? day.date()
            let roll = Int.random(in: 0..<10, using: &rng)
            let journalID = roll < 6 ? personal : (roll < 9 ? work : travel)
            var body: String
            switch journalID {
            case work:
                body = "# " + ["Planning week", "Studio notes", "Quiet Thursday", "Design review"].randomElement(using: &rng)! + "\n\n"
                body += workNotes.randomElement(using: &rng)!
            case travel:
                body = "# " + ["Harbour town", "The ferry", "Old town", "Last day by the sea"].randomElement(using: &rng)! + "\n\n"
                body += travelNotes.randomElement(using: &rng)!
            default:
                body = openings.randomElement(using: &rng)! + "\n\n" + middles.randomElement(using: &rng)!
                if Bool.random(using: &rng) { body += "\n\n" + lists.randomElement(using: &rng)! }
                if Int.random(in: 0..<4, using: &rng) == 0 { body += "\n\n" + middles.randomElement(using: &rng)! }
            }
            var photos: [(AttachmentInfo, Int)] = []
            if photoEvery > 0, i % photoEvery == 0 {
                let info = AttachmentInfo(filename: "photo-\(photoIndex + 1).jpg", kind: .image, byteCount: 0,
                                          pixelWidth: 1600, pixelHeight: 1067)
                photos.append((info, photoIndex))
                let caption = ["The view from the window", "Ferns by the path", "Morning light", "Supper", ""][photoIndex % 5]
                body += "\n\n" + AttachmentMarkup.markup(id: info.id, caption: caption)
                photoIndex += 1
            }
            var tags: [String] = []
            for _ in 0..<Int.random(in: 0..<3, using: &rng) { tags.append(tagPool.randomElement(using: &rng)!) }
            if journalID == travel { tags.append("travel") }
            let entry = Entry(journalID: journalID, day: day, createdAt: created, modifiedAt: created, body: body,
                              tags: Tags.merge(tags), starred: Int.random(in: 0..<7, using: &rng) == 0,
                              attachments: photos.map(\.0))
            result.append((entry, photos))
        }
        return result
    }

    /// Creates a complete fixture library in `root` (which must not exist yet). Returns the recovery key.
    public static func makeLibrary(at root: URL, entryCount: Int, iterations: Int = 10_000,
                                   photo: @Sendable (Int) -> Data) async throws -> (Library, String) {
        let (library, recovery) = try Library.create(at: root, passphrase: passphrase, contents: contents(), iterations: iterations)
        var index: [IndexedEntry] = []
        for (entry, photos) in entries(count: entryCount) {
            var entry = entry
            for (n, (info, photoNumber)) in photos.enumerated() {
                let data = photo(photoNumber)
                try await library.saveAttachment(data, id: info.id)
                entry.attachments[n].byteCount = data.count
            }
            try await library.save(entry)
            index.append(await library.indexed(entry))
        }
        try await library.saveIndex(IndexFile(version: IndexFile.currentVersion, entries: index))
        return (library, recovery)
    }
}
