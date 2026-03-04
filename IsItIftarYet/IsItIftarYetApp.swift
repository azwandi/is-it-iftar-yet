import SwiftUI
import AppKit

// MARK: - Zone Model

struct Zone: Identifiable {
    let id: String   // e.g. "WLY01"
    let name: String // e.g. "Kuala Lumpur"
}

let allZones: [Zone] = [
    Zone(id: "JHR01", name: "Johor Bahru"),
    Zone(id: "JHR02", name: "Kota Tinggi"),
    Zone(id: "JHR03", name: "Mersing"),
    Zone(id: "JHR04", name: "Batu Pahat"),
    Zone(id: "KDH01", name: "Kota Setar"),
    Zone(id: "KDH02", name: "Kubang Pasu"),
    Zone(id: "KDH03", name: "Padang Terap"),
    Zone(id: "KDH04", name: "Sik"),
    Zone(id: "KDH05", name: "Baling"),
    Zone(id: "KDH06", name: "Kuala Muda"),
    Zone(id: "KDH07", name: "Langkawi"),
    Zone(id: "KTN01", name: "Kota Bharu"),
    Zone(id: "KTN03", name: "Pasir Mas"),
    Zone(id: "MLK01", name: "Melaka"),
    Zone(id: "NGS01", name: "Seremban"),
    Zone(id: "NGS02", name: "Jelebu"),
    Zone(id: "PHG01", name: "Kuantan"),
    Zone(id: "PHG02", name: "Pekan"),
    Zone(id: "PHG03", name: "Rompin"),
    Zone(id: "PHG04", name: "Temerloh"),
    Zone(id: "PHG05", name: "Jerantut"),
    Zone(id: "PHG06", name: "Cameron Highlands"),
    Zone(id: "PLS01", name: "Perlis"),
    Zone(id: "PNG01", name: "Pulau Pinang"),
    Zone(id: "PRK01", name: "Ipoh"),
    Zone(id: "PRK02", name: "Taiping"),
    Zone(id: "PRK03", name: "Teluk Intan"),
    Zone(id: "PRK04", name: "Seri Manjung"),
    Zone(id: "PRK05", name: "Kuala Kangsar"),
    Zone(id: "PRK06", name: "Gerik"),
    Zone(id: "PRK07", name: "Lenggong"),
    Zone(id: "SBH01", name: "Kota Kinabalu"),
    Zone(id: "SBH02", name: "Ranau"),
    Zone(id: "SBH03", name: "Kota Belud"),
    Zone(id: "SBH04", name: "Tuaran"),
    Zone(id: "SBH05", name: "Penampang"),
    Zone(id: "SBH06", name: "Sandakan"),
    Zone(id: "SBH07", name: "Beluran"),
    Zone(id: "SBH08", name: "Lahad Datu"),
    Zone(id: "SBH09", name: "Semporna"),
    Zone(id: "SGR01", name: "Gombak"),
    Zone(id: "SGR02", name: "Klang"),
    Zone(id: "SGR03", name: "Hulu Langat"),
    Zone(id: "SWK01", name: "Kuching"),
    Zone(id: "SWK02", name: "Samarahan"),
    Zone(id: "SWK03", name: "Serian"),
    Zone(id: "SWK04", name: "Sri Aman"),
    Zone(id: "SWK05", name: "Betong"),
    Zone(id: "SWK06", name: "Sarikei"),
    Zone(id: "SWK07", name: "Sibu"),
    Zone(id: "SWK08", name: "Miri"),
    Zone(id: "SWK09", name: "Limbang"),
    Zone(id: "TRG01", name: "Kuala Terengganu"),
    Zone(id: "TRG02", name: "Dungun"),
    Zone(id: "TRG03", name: "Kemaman"),
    Zone(id: "TRG04", name: "Besut"),
    Zone(id: "WLY01", name: "Kuala Lumpur"),
    Zone(id: "WLY02", name: "Putrajaya"),
]

// MARK: - JAKIM API Response

struct PrayerTimeResponse: Decodable {
    let prayerTime: [PrayerTimeEntry]
    let status: String
}

struct PrayerTimeEntry: Decodable {
    let date: String
    let imsak: String
    let fajr: String
    let syuruk: String
    let dhuhr: String
    let asr: String
    let maghrib: String
    let isha: String
}

struct PrayerTimes {
    let iftar: Date        // today's maghrib
    let nextFajr: Date     // tomorrow's fajr — countdown resumes after this
    let todayEntry: PrayerTimeEntry
}

// MARK: - Iftar Service

actor IftarService {
    static let shared = IftarService()

    private let baseURL = "https://www.e-solat.gov.my/index.php"

    /// Date formatter matching the API's date field, e.g. "04-Mar-2026"
    private let apiDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd-MMM-yyyy"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func fetchPrayerTimes(for zoneID: String) async throws -> PrayerTimes {
        var components = URLComponents(string: baseURL)!
        components.queryItems = [
            URLQueryItem(name: "r", value: "esolatApi/takwimsolat"),
            URLQueryItem(name: "zone", value: zoneID),
            URLQueryItem(name: "period", value: "month"),
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let response = try JSONDecoder().decode(PrayerTimeResponse.self, from: data)

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today)!

        guard let todayEntry = response.prayerTime.first(where: {
            apiDateFormatter.date(from: $0.date).map { cal.isDate($0, inSameDayAs: today) } ?? false
        }) else {
            throw URLError(.cannotParseResponse)
        }

        let iftar = try parseTime(todayEntry.maghrib, on: today)

        // Try to find tomorrow's entry in this month's data; if it spills into next month
        // (last day of month), fall back to using the same fajr offset by 1 day.
        let nextFajr: Date
        if let tomorrowEntry = response.prayerTime.first(where: {
            apiDateFormatter.date(from: $0.date).map { cal.isDate($0, inSameDayAs: tomorrow) } ?? false
        }) {
            nextFajr = try parseTime(tomorrowEntry.fajr, on: tomorrow)
        } else {
            // Last day of month — approximate with today's fajr shifted by 1 day
            nextFajr = try parseTime(todayEntry.fajr, on: tomorrow)
        }

        return PrayerTimes(iftar: iftar, nextFajr: nextFajr, todayEntry: todayEntry)
    }

    /// Parses "HH:mm:ss" and places it on the given calendar day.
    private func parseTime(_ timeString: String, on day: Date) throws -> Date {
        let parts = timeString.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { throw URLError(.cannotParseResponse) }

        var cal = Calendar.current
        cal.timeZone = .current
        var components = cal.dateComponents([.year, .month, .day], from: day)
        components.hour = parts[0]
        components.minute = parts[1]
        components.second = parts.count >= 3 ? parts[2] : 0

        guard let date = cal.date(from: components) else {
            throw URLError(.cannotParseResponse)
        }
        return date
    }
}

// MARK: - App Entry Point

@main
struct IsItIftarYetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var timer: Timer?
    var prayerTimes: PrayerTimes?
    var selectedZone: Zone = allZones.first(where: { $0.id == "WLY01" }) ?? allZones[0]

    // UserDefaults key for persisting zone selection
    private let zoneKey = "selectedZoneID"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // Restore saved zone if any
        if let savedID = UserDefaults.standard.string(forKey: zoneKey),
           let zone = allZones.first(where: { $0.id == savedID }) {
            selectedZone = zone
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.title = "🌙 Loading…"
        }

        buildMenu()
        startTimer()
        fetchPrayerTimes()
    }

    // MARK: - Menu

    func buildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // Prayer times for today
        if let entry = prayerTimes?.todayEntry {
            let prayers: [(String, String, String)] = [
                ("Imsak",   entry.imsak,   "moon.zzz"),
                ("Fajr",    entry.fajr,    "sunrise"),
                ("Syuruk",  entry.syuruk,  "sun.horizon"),
                ("Dhuhr",   entry.dhuhr,   "sun.max"),
                ("Asr",     entry.asr,     "sun.min"),
                ("Maghrib", entry.maghrib, "sunset"),
                ("Isha",    entry.isha,    "moon.stars"),
            ]

            let menuFontSize = NSFont.menuFont(ofSize: 0).pointSize
            let now = Date()
            var nextPrayerFound = false

            // Right-align the time at a fixed position, matching World Clock style
            let paraStyle = NSMutableParagraphStyle()
            paraStyle.tabStops = [NSTextTab(textAlignment: .right, location: 180)]

            for (name, time, symbol) in prayers {
                let display = time.count >= 5 ? String(time.prefix(5)) : time

                // Determine if this is the next upcoming prayer
                let prayerDate = timeAsDateToday(display)
                let isNext = !nextPrayerFound && (prayerDate.map { $0 > now } ?? false)
                if isNext { nextPrayerFound = true }

                let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")

                // "Name\tHH:mm" — tab pushes time to the right-aligned column
                let nameColor: NSColor = isNext ? .labelColor : .secondaryLabelColor
                let timeColor: NSColor = isNext ? .labelColor : .secondaryLabelColor
                let nameFont: NSFont = isNext ? .boldSystemFont(ofSize: menuFontSize) : .menuFont(ofSize: 0)
                let timeFont = NSFont.monospacedDigitSystemFont(ofSize: menuFontSize, weight: isNext ? .semibold : .regular)

                let str = NSMutableAttributedString(
                    string: "\(name)\t\(display)",
                    attributes: [.paragraphStyle: paraStyle]
                )
                let nameRange = NSRange(location: 0, length: name.count)
                let timeRange = NSRange(location: name.count + 1, length: display.count)
                str.addAttributes([.font: nameFont, .foregroundColor: nameColor], range: nameRange)
                str.addAttributes([.font: timeFont, .foregroundColor: timeColor], range: timeRange)

                item.attributedTitle = str
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
                // Keep enabled so attributedTitle colours are respected; no action so nothing happens on click
                item.isEnabled = true
                item.target = nil
                item.action = nil
                menu.addItem(item)
            }
        } else {
            let loading = NSMenuItem(title: "Loading prayer times…", action: nil, keyEquivalent: "")
            loading.isEnabled = false
            menu.addItem(loading)
        }

        menu.addItem(NSMenuItem.separator())

        // Zone submenu
        let zoneMenu = NSMenu()
        for zone in allZones {
            let item = NSMenuItem(
                title: "\(zone.id) – \(zone.name)",
                action: #selector(selectZone(_:)),
                keyEquivalent: ""
            )
            item.representedObject = zone
            item.state = zone.id == selectedZone.id ? .on : .off
            zoneMenu.addItem(item)
        }
        let zoneItem = NSMenuItem(title: "Zone: \(selectedZone.name)", action: nil, keyEquivalent: "")
        menu.addItem(zoneItem)
        menu.setSubmenu(zoneMenu, for: zoneItem)

        menu.addItem(NSMenuItem.separator())
        let creditItem = NSMenuItem(title: "Made by Azwandi with AI 🤖", action: nil, keyEquivalent: "")
        creditItem.isEnabled = false
        menu.addItem(creditItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem?.menu = menu
    }

    @objc func selectZone(_ sender: NSMenuItem) {
        guard let zone = sender.representedObject as? Zone else { return }
        selectedZone = zone
        UserDefaults.standard.set(zone.id, forKey: zoneKey)
        prayerTimes = nil
        setTitle("🌙 Loading…")
        buildMenu()
        fetchPrayerTimes()
    }

    // MARK: - Timer

    func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateTitle()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    // MARK: - API Fetch

    func fetchPrayerTimes() {
        let zoneID = selectedZone.id
        Task { [weak self] in
            do {
                let times = try await IftarService.shared.fetchPrayerTimes(for: zoneID)
                await MainActor.run {
                    self?.prayerTimes = times
                    self?.buildMenu()
                    self?.updateTitle()
                }
            } catch {
                await MainActor.run {
                    self?.setTitle("🌙 Error")
                }
            }
        }
    }

    // MARK: - Title Update

    func updateTitle() {
        guard let times = prayerTimes else { return }

        let now = Date()
        let diffToIftar = times.iftar.timeIntervalSince(now)

        if diffToIftar > 0 {
            // Before iftar — countdown
            setTitle("🌙 Iftar in \(formatDuration(diffToIftar))")
        } else {
            // After iftar
            let elapsedSinceIftar = -diffToIftar
            let twoHours: TimeInterval = 2 * 3600

            if elapsedSinceIftar <= twoHours {
                // Within 2 hours — show countup
                setTitle("✅ Iftar was \(formatDuration(elapsedSinceIftar)) ago")
            } else {
                // More than 2 hours after iftar
                let diffToNextFajr = times.nextFajr.timeIntervalSince(now)
                if diffToNextFajr > 0 {
                    // Waiting for next fajr — just show icon
                    setTitle("🌙")
                } else {
                    // Past next fajr — data is stale, refetch for the new day
                    prayerTimes = nil
                    setTitle("🌙 Loading…")
                    fetchPrayerTimes()
                }
            }
        }
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%dh %02dm", hours, minutes)
        } else if minutes > 0 {
            return String(format: "%dm", minutes)
        } else {
            return String(format: "%ds", seconds)
        }
    }

    private func setTitle(_ title: String) {
        statusItem?.button?.title = title
    }

    /// Parses "HH:mm" into a Date on today, used for highlighting the next upcoming prayer.
    private func timeAsDateToday(_ hmString: String) -> Date? {
        let parts = hmString.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        var cal = Calendar.current
        cal.timeZone = .current
        var components = cal.dateComponents([.year, .month, .day], from: Date())
        components.hour = parts[0]
        components.minute = parts[1]
        components.second = 0
        return cal.date(from: components)
    }
}
