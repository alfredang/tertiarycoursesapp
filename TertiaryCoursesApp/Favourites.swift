import SwiftUI

// MARK: - Model

/// A course the learner starred (`GET mobileapi/learner/favourites`). The list is shared
/// with the website's Browse Courses page, so it can hold funded courses that are not in
/// the app's catalog: always render favourites from this reply, never from the catalog.
struct FavouriteCourse: Decodable, Identifiable, Hashable {
    let id: Int
    let sku: String
    let title: String
    let image: String
    /// The course page (register); empty when the course is no longer offered.
    let url: String
    let duration: String
    let active: Bool
    let funded: Bool
    /// Funding pill labels, as on the website.
    let badges: [String]
    /// Funding validity text.
    let validity: String
    /// "Direct Application" link, only for some funded courses.
    let directUrl: String
    /// Upcoming class date labels, earliest first.
    let schedules: [String]

    private enum CodingKeys: String, CodingKey {
        case id, sku, title, image, url, duration, active, funded, badges, validity, directUrl, schedules
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: key)) ?? "" }
        func list(_ key: CodingKeys) -> [String] { (try? c.decodeIfPresent([String].self, forKey: key)) ?? [] }
        id = try c.decode(Int.self, forKey: .id)
        sku = text(.sku)
        title = text(.title)
        image = text(.image)
        url = text(.url)
        duration = text(.duration)
        active = (try? c.decodeIfPresent(Bool.self, forKey: .active)) ?? true
        funded = (try? c.decodeIfPresent(Bool.self, forKey: .funded)) ?? false
        badges = list(.badges).filter { !$0.isEmpty }
        validity = text(.validity)
        directUrl = text(.directUrl)
        schedules = list(.schedules).filter { !$0.isEmpty }
    }

    var imageURL: URL? { image.isEmpty ? nil : URL(string: image) }
    var pageURL: URL? { active && !url.isEmpty ? URL(string: url) : nil }
    var directURL: URL? { directUrl.isEmpty ? nil : URL(string: directUrl) }
}

/// `learner/favourites`, and the body of `learner/favourite` after a star or unstar.
struct FavouritesReply: Decodable {
    let ids: [Int]
    let courses: [FavouriteCourse]
}

// MARK: - Store

/// The signed-in learner's starred courses. Cleared on sign-out.
@MainActor
final class FavouritesStore: ObservableObject {
    @Published private(set) var ids: Set<Int> = []
    /// nil until the first load.
    @Published private(set) var courses: [FavouriteCourse]?
    @Published private(set) var loadError: String?
    /// The server's message when a star could not be saved.
    @Published var toggleError: String?

    private var busy: Set<Int> = []
    /// Bumped on sign-out, so a reply that lands afterwards is dropped.
    private var generation = 0

    func isFavourite(_ id: Int) -> Bool { ids.contains(id) }

    /// Reloads the list from the site (the website's Browse Courses page shares it).
    func refresh() async {
        guard Keychain.read() != nil else { return }
        let gen = generation
        do {
            // Unstructured, so a redraw or pull-to-refresh cannot cancel it half way.
            let reply: FavouritesReply = try await Task { try await API.shared.get("learner/favourites") }.value
            // A star still being saved answers with the newer list itself.
            guard gen == generation, busy.isEmpty else { return }
            apply(reply)
            loadError = nil
        } catch {
            guard gen == generation else { return }
            if courses == nil { loadError = error.localizedDescription }
        }
    }

    /// Stars or unstars a course at once; puts it back and reports the error if the site refuses.
    func toggle(_ id: Int) async {
        guard Keychain.read() != nil, !busy.contains(id) else { return }
        let on = !ids.contains(id)
        busy.insert(id)
        defer { busy.remove(id) }
        let gen = generation
        let before = (ids, courses)
        if on {
            ids.insert(id)
        } else {
            ids.remove(id)
            courses?.removeAll { $0.id == id }
        }
        do {
            let reply: FavouritesReply = try await Task {
                try await API.shared.post("learner/favourite", body: ["product_id": id, "on": on])
            }.value
            guard gen == generation else { return }
            apply(reply)
        } catch {
            guard gen == generation else { return }
            (ids, courses) = before
            toggleError = error.localizedDescription
        }
    }

    func clear() {
        generation += 1
        ids = []
        courses = nil
        loadError = nil
        toggleError = nil
    }

    private func apply(_ reply: FavouritesReply) {
        ids = Set(reply.ids).union(reply.courses.map(\.id))
        courses = reply.courses
    }
}

extension LearnerStore {
    /// Learners (and trainers in their own view) star courses; guests and staff views do not.
    var canFavourite: Bool { isSignedIn && !locked && staffRole == nil }
}

extension Theme {
    /// The star of a favourite: amber on light (3:1 on white), yellow on dark.
    static let star = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1.0, green: 0.80, blue: 0.0, alpha: 1)
        : UIColor(red: 196 / 255, green: 132 / 255, blue: 0, alpha: 1) })
}

private func tapFeedback() {
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
}

// MARK: - Star controls

/// The star on a course card. Lay it over the card, never inside its NavigationLink,
/// so a tap stars the course and does not open it.
struct FavouriteStar: View {
    let courseId: Int
    @EnvironmentObject private var favourites: FavouritesStore

    var body: some View {
        let on = favourites.isFavourite(courseId)
        Button {
            tapFeedback()
            Task { await favourites.toggle(courseId) }
        } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.title3.weight(.semibold))
                .foregroundStyle(on ? Theme.star : Color.secondary)
                .symbolEffect(.bounce, value: on)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Remove from favourites" : "Add to favourites")
    }
}

/// The labelled star button on a course page.
struct FavouriteButton: View {
    let courseId: Int
    @EnvironmentObject private var favourites: FavouritesStore

    var body: some View {
        let on = favourites.isFavourite(courseId)
        Button {
            tapFeedback()
            Task { await favourites.toggle(courseId) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: on ? "star.fill" : "star")
                    .foregroundStyle(on ? Theme.star : Theme.accent)
                    .symbolEffect(.bounce, value: on)
                Text(on ? "Favourited" : "Add to Favourites")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(Theme.accent)
        .controlSize(.large)
        .accessibilityLabel(on ? "Remove from favourites" : "Add to favourites")
        .accessibilityValue(on ? "Favourited" : "")
    }
}

/// A funding pill, as on the website's course cards.
struct FundingBadge: View {
    let text: String

    var body: some View {
        StatusChip(text: text, color: text.localizedCaseInsensitiveContains("expired") ? Theme.warning : Theme.accent)
    }
}

// MARK: - Lists

/// Every starred course, from the site's reply; `query` narrows it by code or title.
struct FavouritesList: View {
    var query: String = ""
    @EnvironmentObject private var favourites: FavouritesStore

    var body: some View {
        if let list = favourites.courses {
            let shown = query.isEmpty ? list : list.filter {
                "\($0.sku) \($0.title)".localizedCaseInsensitiveContains(query)
            }
            if list.isEmpty {
                ContentUnavailableView {
                    Label("No favourites yet", systemImage: "star")
                } description: {
                    Text("No favourites yet. Tap the star on a course to save it here.")
                }
                .padding(.top, 40)
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query).padding(.top, 40)
            } else {
                ForEach(shown) { course in
                    NavigationLink(value: course) { FavouriteCard(course: course) }
                        .buttonStyle(.plain)
                        .overlay(alignment: .topTrailing) { FavouriteStar(courseId: course.id).padding(4) }
                }
            }
        } else if let err = favourites.loadError {
            ErrorCard(message: err) { Task { await favourites.refresh() } }
        } else {
            ProgressView("Loading favourites…").frame(maxWidth: .infinity).padding(.top, 40)
        }
    }
}

struct FavouriteCard: View {
    let course: FavouriteCourse

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                CourseThumb(url: course.imageURL)
                VStack(alignment: .leading, spacing: 5) {
                    Text(course.sku)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Text(course.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                }
                .padding(.trailing, 30)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !course.badges.isEmpty {
                FlowLayout(spacing: 6, centred: false) {
                    ForEach(course.badges, id: \.self) { FundingBadge(text: $0) }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                if !course.duration.isEmpty { Label(course.duration, systemImage: "clock") }
                Spacer(minLength: 10)
                if !course.active {
                    Label("No longer offered", systemImage: "exclamationmark.circle")
                } else if let next = course.schedules.first {
                    Label("Next: \(next)", systemImage: "calendar")
                        .multilineTextAlignment(.trailing)
                } else {
                    Label("No dates yet", systemImage: "calendar")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
    }
}

// MARK: - Screens

/// Account → Explore → My Favourites.
struct FavouritesView: View {
    @EnvironmentObject private var favourites: FavouritesStore
    @State private var opened: FavouriteCourse?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let n = favourites.courses?.count, n > 0 {
                    Text("\(n) favourite\(n == 1 ? "" : "s") · shared with Browse Courses on \(Site.websiteLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                FavouritesList()
            }
            .padding(20)
        }
        .background(Theme.page)
        .pullToRefresh { await favourites.refresh() }
        .task { await favourites.refresh() }
        .navigationTitle("My Favourites")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: FavouriteCourse.self) { FavouriteDetailView(course: $0) }
        .navigationDestination(item: $opened) { FavouriteDetailView(course: $0) }
        #if DEBUG
        // Screenshot automation: OPEN_FAVOURITE=<course id> opens that favourite.
        .onChange(of: favourites.courses) { _, list in
            if opened == nil, let id = ProcessInfo.processInfo.environment["OPEN_FAVOURITE"].flatMap(Int.init) {
                opened = list?.first { $0.id == id }
            }
        }
        #endif
    }
}

/// A starred course: its funding, every upcoming class date and the ways to register.
struct FavouriteDetailView: View {
    let course: FavouriteCourse

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let image = course.imageURL {
                    AsyncImage(url: image) { phase in
                        if let img = phase.image {
                            img.resizable().scaledToFit()
                        } else {
                            Color.clear.frame(height: 1)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                InfoCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(course.sku)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text(course.title).font(.title3.bold())
                        if !course.badges.isEmpty {
                            FlowLayout(spacing: 6, centred: false) {
                                ForEach(course.badges, id: \.self) { FundingBadge(text: $0) }
                            }
                        }
                        Divider()
                        LabeledContent("Course code", value: course.sku)
                        if !course.duration.isEmpty {
                            LabeledContent("Duration", value: course.duration)
                        }
                        if !course.validity.isEmpty {
                            LabeledContent("Funding validity", value: course.validity)
                        }
                        if !course.active {
                            Label("This course is no longer offered.", systemImage: "exclamationmark.circle")
                                .font(.subheadline)
                                .foregroundStyle(Theme.warning)
                        }
                    }
                }

                InfoCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Upcoming Classes", systemImage: "calendar")
                            .font(.headline)
                            .foregroundStyle(Theme.accent)
                        if course.schedules.isEmpty {
                            Text(course.active
                                 ? "No class dates are open yet. Check the course page later, or enquire for the next run."
                                 : "There are no upcoming classes for this course.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(course.schedules.enumerated()), id: \.offset) { index, date in
                                if index > 0 { Divider() }
                                HStack {
                                    Text(date).font(.subheadline)
                                    Spacer(minLength: 8)
                                    if index == 0 { StatusChip(text: "Next", color: Theme.success) }
                                }
                            }
                        }
                    }
                }

                if let url = course.pageURL {
                    Link(destination: url) {
                        Label("View Schedule & Register", systemImage: "calendar")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.brand)
                    .controlSize(.large)
                }

                if let url = course.directURL {
                    Link(destination: url) {
                        Label("Direct Application", systemImage: "arrow.up.right.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.accent)
                    .controlSize(.large)
                }

                FavouriteButton(courseId: course.id)
            }
            .padding(20)
        }
        .background(Theme.page)
        .navigationTitle(course.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
