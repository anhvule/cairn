/// The sample notes. Change a case only when it is wrong, never to raise a
/// score: numbers are comparable only over the same cases.
extension EnrichmentCase {
    private static func make(
        _ name: String,
        _ note: String,
        existing: [String] = [],
        title: String,
        titleWords: [[String]],
        topics: [[String]],
        alsoFine: [String] = []
    ) -> EnrichmentCase {
        EnrichmentCase(
            input: Input(name: name, note: note, existingTags: existing),
            // Each topic under the tag already in use for it, if there is one.
            expected: Filing(title: title, tags: topics.map { topic in
                existing.first { EnrichmentScore.mentions($0, any: topic) } ?? topic[0]
            }),
            titleWords: titleWords,
            topics: topics,
            alsoFine: alsoFine
        )
    }

    static let all: [EnrichmentCase] = [
        make(
            "infra-spend",
            "We're overspending on infra. The staging cluster runs all weekend and nobody uses it. Ask Priya about shutting it down on Fridays.",
            title: "Cut weekend staging cluster costs",
            titleWords: [["infra", "staging", "cluster", "cloud"], ["cost", "spend", "overspend", "shut", "waste", "budget", "weekend"]],
            topics: [["infrastructure", "infra", "staging", "cloud", "devops", "cluster"], ["cost", "budget", "spend", "saving", "finance"]]),
        make(
            "groceries",
            "Milk, eggs, spinach, two lemons, oat flour and dish soap.",
            existing: ["budget", "cloud", "hiring"],
            title: "Grocery list",
            titleWords: [["grocer", "shopping"]],
            topics: [["grocer", "shopping", "food"]],
            alsoFine: ["household", "errand", "list", "cook"]),
        make(
            "dentist",
            "Dentist moved my cleaning to Tuesday the 14th at 8:30. Bring the new insurance card.",
            existing: ["budget", "infra"],
            title: "Dentist cleaning moved to Tuesday",
            titleWords: [["dent", "teeth", "cleaning"]],
            topics: [["dent", "teeth", "health", "medical"], ["appointment", "schedul", "calendar", "reminder", "insurance"]]),
        make(
            "bike-repair",
            "Rear brake on the bike is squealing and the chain skips in third gear. Take it to the shop before the Sunday ride.",
            existing: ["groceries", "hiring", "budget"],
            title: "Fix bike brake and chain",
            titleWords: [["bike", "bicycle"], ["repair", "fix", "brake", "chain", "service", "maintenance"]],
            topics: [["bike", "bicycle", "cycling"], ["repair", "maintenance", "service", "fix"]]),
        make(
            "ios-interview",
            "Interviewed a candidate for the iOS role. Strong on SwiftUI, weak on concurrency: could not explain actor reentrancy. Lean no, but ask Minh for a second opinion.",
            existing: ["hiring", "infra"],
            title: "iOS candidate interview feedback",
            titleWords: [["ios", "candidate"], ["interview", "feedback", "candidate", "assessment", "evaluation"]],
            topics: [["hiring", "interview", "recruit"]],
            alsoFine: ["ios", "swift", "candidate", "feedback", "engineering"]),
        make(
            "offsite",
            "Offsite ideas: two days in Da Lat in March, one day of planning and one of hiking. Need a headcount by Friday to book the house.",
            existing: ["company offsite", "budget"],
            title: "Da Lat offsite plan",
            titleWords: [["offsite", "da lat", "retreat"]],
            topics: [["offsite", "retreat"]],
            alsoFine: ["planning", "travel", "team", "da lat", "hiking", "event"]),
        make(
            "pho-recipe",
            "Mum's pho broth: roast the onion and ginger first, simmer the bones for six hours, add the star anise only in the last hour or it turns bitter.",
            existing: ["groceries", "health"],
            title: "Mum's pho broth method",
            titleWords: [["pho", "broth"]],
            topics: [["cook", "recipe", "food"]],
            alsoFine: ["pho", "broth", "family", "soup"]),
        make(
            "book-quote",
            "From the book on habits: you do not rise to the level of your goals, you fall to the level of your systems. Try this for the writing routine.",
            title: "Systems over goals for writing",
            titleWords: [["system", "habit", "goal"]],
            topics: [["habit", "productivity", "system", "routine"]],
            alsoFine: ["book", "quote", "writing", "goal", "reading"]),
        make(
            "passport",
            "Passport expires in August. Renew it before booking the Japan trip, it needs six months left.",
            existing: ["travel", "budget"],
            title: "Renew passport before Japan trip",
            titleWords: [["passport"]],
            topics: [["travel", "trip", "japan"], ["passport", "document", "admin", "renewal"]]),
        make(
            "release-bug",
            "Release blocker: the app crashes on launch when the store is migrating from version one. Reproduced on an old test phone. Do not ship until fixed.",
            existing: ["release", "hiring", "design"],
            title: "Migration crash blocks release",
            titleWords: [["crash"], ["migrat", "launch", "release", "blocker", "store"]],
            topics: [["bug", "crash", "migration"], ["release", "blocker", "ship"]],
            alsoFine: ["app", "ios", "testing"]),
        make(
            "gym",
            "Squats felt heavy at 100 kg today, only managed three sets of five. Sleep was bad. Deload next week.",
            existing: ["health", "work"],
            title: "Heavy squats, deload next week",
            titleWords: [["squat", "deload", "workout", "training", "gym", "lift"]],
            topics: [["fitness", "gym", "training", "workout", "strength", "exercise", "health"]],
            alsoFine: ["squat", "sleep", "recovery"]),
        make(
            "rent",
            "Landlord says rent goes up 8% from January. Compare two other flats nearby before signing the renewal.",
            existing: ["budget", "travel"],
            title: "Rent increase and other flats",
            titleWords: [["rent"]],
            topics: [["rent", "hous", "flat", "apartment", "home", "lease"]],
            alsoFine: ["budget", "finance", "money", "cost"]),
        make(
            "design-review",
            "Design review: the empty state needs a single clear button. Drop the three-step tour, nobody finishes it. Anna will redo the mockups by Wednesday.",
            existing: ["design", "release"],
            title: "Simplify empty state and drop tour",
            titleWords: [["empty state", "onboarding", "tour", "design"]],
            topics: [["design", "ux", "ui"]],
            alsoFine: ["onboarding", "mockup", "review", "product"]),
        make(
            "gift",
            "Gift ideas for Dad's 60th: a good fountain pen, the cast iron pan he keeps mentioning, or a weekend fishing trip together.",
            existing: ["family", "infra"],
            title: "Gift ideas for Dad's 60th",
            titleWords: [["gift", "present", "birthday"], ["dad", "father", "60th"]],
            topics: [["gift", "present", "birthday"], ["family", "dad", "father"]]),
        make(
            "garden",
            "Tomato leaves are yellowing from the bottom up. Probably overwatering. Water every other day and add compost on Saturday.",
            existing: ["groceries", "health", "budget"],
            title: "Yellowing tomato leaves",
            titleWords: [["tomato", "plant", "leaf", "leaves", "garden"]],
            topics: [["garden", "plant", "tomato"]],
            alsoFine: ["watering", "compost", "care"]),
        make(
            "one-on-one",
            "1:1 with Sam. They want to lead the next project and feel code reviews take too long. Agreed on a one-day review target and to revisit the lead role in a month.",
            existing: ["management", "hiring", "recipes"],
            title: "One-on-one with Sam",
            titleWords: [["sam", "1 1", "one on one"]],
            topics: [["1 1", "one on one", "management", "feedback", "career", "leadership", "meeting"]],
            alsoFine: ["review", "team", "project", "growth"]),
        make(
            "app-idea",
            "App idea: point the camera at a restaurant menu and get each dish explained in your own language, all offline on the phone.",
            title: "Offline menu translator app idea",
            titleWords: [["menu"]],
            topics: [["idea", "app"], ["translat", "menu", "restaurant", "language", "travel", "food"]],
            alsoFine: ["offline", "ai", "camera"]),
        make(
            "vi-meeting",
            "Họp với khách hàng sáng thứ Năm. Họ muốn có bản demo trước cuối tháng và hỏi về chi phí bảo trì hằng năm.",
            existing: ["budget", "recipes"],
            title: "Họp khách hàng về bản demo",
            titleWords: [["khách", "họp", "chi phí"]],
            topics: [["khách", "họp", "client", "customer", "meeting"], ["demo", "chi phí", "bảo trì", "cost", "maintenance"]],
            alsoFine: ["budget", "dự án"]),
        make(
            "vi-shopping",
            "Mua quà Trung thu cho hai đứa nhỏ: lồng đèn và một hộp bánh nướng. Nhớ đặt trước ngày mười.",
            existing: ["hiring", "infra"],
            title: "Mua quà Trung thu",
            titleWords: [["trung thu", "quà"]],
            topics: [["trung thu", "quà", "lễ", "mid autumn", "gift"]],
            alsoFine: ["mua sắm", "gia đình", "family", "shopping", "bánh", "con"]),
        make(
            "budget-review",
            "Quarterly numbers: marketing is 12% over plan, tooling is under. Move the unused tooling money across and flag it to finance before month end.",
            existing: ["budget", "infra", "recipes"],
            title: "Quarterly budget reallocation",
            titleWords: [["quarter", "budget", "marketing", "tooling"], ["budget", "over", "move", "realloc", "shift", "finance", "review", "number", "spend"]],
            topics: [["budget"]],
            alsoFine: ["finance", "marketing", "tooling", "quarter"]),
    ]
}
