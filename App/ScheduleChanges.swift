import Foundation

/// Що змінилося в графіку черги й як про це сказати. Правила й тексти ті самі, що в мобільному «Світлі».
struct ScheduleChange: Equatable {
    let day: String
    let title: String
    let body: String

    /// - Parameter known: графік, про який людина вже знає.
    static func find(queue: String, known: [String: DaySchedule], new: [String: DaySchedule], now: Date) -> [ScheduleChange] {
        ["сьогодні", "завтра"].enumerated().compactMap { offset, label in
            let start = Kyiv.calendar.date(byAdding: .day, value: offset, to: Kyiv.startOfDay(now))!
            let key = Kyiv.key(start)
            guard let day = new[key], day != known[key] else { return nil }
            return find(queue, known[key], day, from: start, isToday: offset == 0, label: label, now: now).map { ScheduleChange(day: key, title: $0.title, body: $0.body) }
        }
    }

    /// Що сказати про місця одного регіону. Про однакову чергу досить сказати раз: першому місцю, яке хоче знати.
    static func news(for places: [Place], known: [String: DaySchedule], new: [String: DaySchedule], now: Date) -> [(place: Place, change: ScheduleChange)] {
        var queues: Set<String> = []
        return places.filter { $0.tellsChanges && queues.insert($0.queue).inserted }.flatMap { place in
            find(queue: place.queue, known: known, new: new, now: now).map { (place, $0) }
        }
    }

    private static func find(_ queue: String, _ known: DaySchedule?, _ new: DaySchedule, from start: Date, isToday: Bool, label: String,
                             now: Date) -> (title: String, body: String)? {
        let wasEmergency = known?.isEmergency(queue) == true
        if new.isEmergency(queue) {
            return isToday && !wasEmergency ? (DaySchedule.emergencyTitle, DaySchedule.emergencyNote) : nil
        }
        guard let slots = new.queues[queue] else { return nil }
        func outages(_ slots: [SlotState]) -> [Segment] { segments(for: slots, dayStart: start).filter { $0.state == .off } }
        let after = outages(slots)
        guard let old = known?.queues[queue] else {
            return ("Графік на \(label) \(wasEmergency && isToday ? "знову діє" : "вже є")",
                    after.isEmpty ? "Відключень не заплановано." : "\(Fmt.outages(after.count)), загалом \(Fmt.total(after)) без світла.")
        }
        // Те саме джерело переказало інакше: у наборі-копії бракує частини перемикань.
        if known?.source != new.source, let stamp = Fmt.stamp(new.published), stamp == Fmt.stamp(known?.published) { return nil }

        let before = outages(old)
        let removed = before.filter { !after.contains($0) }, added = after.filter { !before.contains($0) }
        guard (removed + added).contains(where: { $0.end > now }) else { return nil }
        let day = isToday ? "" : "Завтра · "

        if removed.count == 1, added.count == 1, let was = removed.first, let will = added.first, was.start == will.start,
           hasLight(old, at: was.end, start), hasLight(slots, at: will.end, start) {
            let shift = will.end.timeIntervalSince(was.end)
            return ("Світло буде на \(abs(shift) == 3600 ? "годину" : Fmt.duration(abs(shift))) \(shift > 0 ? "пізніше" : "раніше")",
                    "\(day)Увімкнення перенесли з \(Kyiv.hm(was.end)) на \(Kyiv.hm(will.end)).")
        }
        if removed.isEmpty, added.count == 1 {
            return ("Додали відключення на \(label)", "Без світла з \(Kyiv.hm(added[0].start)) до \(Kyiv.hmEnd(added[0].end)).")
        }
        if added.isEmpty, removed.count == 1, let was = removed.first,
           segments(for: slots, dayStart: start).contains(where: { $0.state == .on && $0.start <= was.start && $0.end >= was.end }) {
            return ("Відключення скасували 💛", "\(day)З \(Kyiv.hm(was.start)) до \(Kyiv.hmEnd(was.end)) світло має бути.")
        }
        func ahead(_ list: [Segment]) -> String { list.filter { $0.end > now }.map(Fmt.range).joined(separator: ", ") }
        let (isNow, was) = (ahead(after), ahead(before))
        return ("Графік на \(label) змінився",
                isNow.isEmpty ? "Перевірте оновлений графік." : "Тепер без світла \(isNow) (було \(was.isEmpty ? "без відключень" : was)).")
    }

    /// Одразу після відключення є світло. Півгодинне перемикання поруч із відключенням теж рахується: світло повертають саме тоді.
    private static func hasLight(_ slots: [SlotState], at end: Date, _ start: Date) -> Bool {
        var slots = slots
        for i in slots.indices where slots[i] == .maybe {
            let (previous, next) = (i > 0 ? slots[i - 1] : .on, i < 47 ? slots[i + 1] : .on)
            if previous != .maybe, next != .maybe, previous == .off || next == .off { slots[i] = .on }
        }
        return segments(for: slots, dayStart: start).contains { $0.state == .on && $0.start == end }
    }
}

/// Як часто питати джерело.
enum WatchPace {
    /// - Parameter misses: скільки разів поспіль джерела не відповіли. Тоді чекаємо щоразу вдвічі довше, до десяти хвилин.
    /// - Returns: секунди.
    static func pause(misses: Int) -> Double { misses == 0 ? 60 : min(600, 30 * pow(2, Double(misses - 1))) }
}
