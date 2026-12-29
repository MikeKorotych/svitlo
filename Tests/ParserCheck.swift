import Foundation

// Запуск: ./Tests/run-parser-check.sh
@main struct ParserCheck {
    static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        var failures = 0
        func check(_ cond: Bool, _ msg: String) { if !cond { failures += 1; print("FAIL:", msg) } else { print("ok:", msg) } }

        let html = try String(contentsOf: dir.appendingPathComponent("2026-11-19.html"), encoding: .utf8)
        let day = try ScheduleParser.parse(html: html, dateKey: "2026-11-19")!
        check(day.queues.count == 12, "12 черг (\(day.queues.count))")
        check(day.note.contains("ГПВ в обсязі"), "текст обленерго розібрано")

        var store = ScheduleStore()
        store.days[day.date] = day
        let dayStart = Kyiv.calendar.date(from: DateComponents(year: 2026, month: 11, day: 19))!
        let segs = segments(for: day.queues["1.2"], dayStart: dayStart).map { "\(Fmt.range($0)) \($0.state.rawValue)" }
        let expected = ["00:00–00:30 1","00:30–03:30 2","03:30–04:00 3","04:00–07:30 1","07:30–11:30 2","11:30–12:00 3",
                        "12:00–13:30 1","13:30–16:30 2","16:30–17:00 3","17:00–19:30 1","19:30–22:00 2","22:00–22:30 3","22:30–24:00 1"]
        check(segs == expected, "1.2 збігається з сайтом обленерго\n  \(segs)")

        // О 17:20 у черги 1.2 є світло до 19:30, далі відключення 19:30–22:00.
        let t = dayStart.addingTimeInterval(17 * 3600 + 20 * 60)
        let st = store.status(queue: "1.2", at: t, switchingAsOn: false)
        check(st.current?.state == .on && st.current.map(Fmt.range) == "17:00–19:30", "зараз світло 17:00–19:30")
        check(st.nextOutage.map(Fmt.range) == "19:30–22:00", "наступне відключення 19:30–22:00")
        let st2 = store.status(queue: "1.2", at: t, switchingAsOn: true)
        check(st2.current.map(Fmt.range) == "16:30–19:30", "як на energy-ua: 16:30–19:30")
        check(st.todayOutages.count == 4, "4 відключення сьогодні")

        let dates = WidgetTimeline.dates(now: t) { store.status(queue: "1.2", at: $0, switchingAsOn: false).current?.end }
        let midnight = Kyiv.calendar.date(byAdding: .day, value: 1, to: dayStart)!
        check(dates.first == t && dates.contains(midnight), "віджет охоплює зараз і київську північ")
        check(dates.contains(st.current!.end) && dates.contains(st.next!.end), "віджет змінює стан на точних межах")
        let dense = WidgetTimeline.dates(now: t) { $0.addingTimeInterval(1800) }
        check(dense.count <= 32 && dense == Set(dense).sorted() && dense.contains(t.addingTimeInterval(1800)),
              "щільний графік має обмежений архів без дублікатів")
        let tomorrowDates = WidgetTimeline.dates(now: t) { $0 < midnight ? nil : midnight.addingTimeInterval(3600) }
        check(tomorrowDates.contains(midnight.addingTimeInterval(3600)), "завтра без сьогоднішнього графіка, захист від зациклення")

        let h18 = try String(contentsOf: dir.appendingPathComponent("2026-11-18.html"), encoding: .utf8)
        let d18 = try ScheduleParser.parse(html: h18, dateKey: "2026-11-18")!
        check(d18.queues["1.2"]?.count == 48, "18.11 розібрано")
        check(try ScheduleParser.parse(html: "  \n", dateKey: "x") == nil, "порожня відповідь = ще не опубліковано")
        let textOnly = try ScheduleParser.parse(html: "<div class=\"gpvinfodetail\">Ліміти не доведено</div>", dateKey: "x")
        check(textOnly?.queues.isEmpty == true && textOnly?.note == "Ліміти не доведено", "відповідь лише з текстом")
        check((try? ScheduleParser.parse(html: "<html><h1>Технічні роботи</h1></html>", dateKey: "x")) == nil,
              "сторінка техробіт відхиляється, кеш не затирається")
        let broken = html.replacingOccurrences(of: "title=\"1.2: 05:00–05:30", with: "title=\"x\"")
        check((try? ScheduleParser.parse(html: broken, dateKey: "x")) == nil, "неповна таблиця відхиляється")
        check(day.published == "19 листопада 2026 06:03", "час публікації графіка (\(day.published ?? "nil"))")
        check(!day.note.contains("Оновлено"), "штамп не потрапляє в текст")

        // 23:00 без графіка на завтра: кінець відомих даних, а не «зміна стану».
        let late = store.status(queue: "1.2", at: dayStart.addingTimeInterval(23 * 3600), switchingAsOn: false)
        check(late.current?.state == .on && late.next == nil && late.nextOutage == nil, "23:00: світло, далі даних немає")

        let quiet = try String(contentsOf: dir.appendingPathComponent("2026-06-01-no-outages.html"), encoding: .utf8)
        let qd = try ScheduleParser.parse(html: quiet, dateKey: "2026-06-01")!
        check(qd.noOutages == true && qd.queues["1.2"]?.allSatisfy { $0 == .on } == true, "«не прогнозується» = світло весь день")
        check(qd.published == "31 травня 2026 20:05" && qd.note.hasSuffix("не прогнозується."), "текст і штамп дня без відключень")

        // Прогрес поточного періоду: о 17:20 минуло 20 хв зі 150 (17:00–19:30).
        check(abs((st.currentProgress ?? -1) - 20.0 / 150.0) < 0.0001, "прогрес періоду 17:00–19:30 о 17:20")
        check(late.currentProgress.map { abs($0 - 30.0 / 90.0) < 0.0001 } == true, "23:00: прогрес рахується до кінця доби")
        check(ScheduleStore().status(queue: "1.2", at: t, switchingAsOn: false).currentProgress == nil, "без даних прогресу немає")
        // Після півночі період, що почався вчора о 22:30, не обнуляється на 00:00.
        var two = store
        var next = day
        next.date = "2026-11-20"
        two.days[next.date] = next
        let after = two.status(queue: "1.2", at: dayStart.addingTimeInterval(24 * 3600 + 12 * 60), switchingAsOn: false)
        check(after.current.map(Fmt.range) == "00:00–00:30" && after.currentBegan.map(Kyiv.hm) == "22:30", "період через північ починається з 22:30")
        check(abs((after.currentProgress ?? -1) - 102.0 / 120.0) < 0.0001, "прогрес через північ: 102 хв зі 120")

        // --- DTEK-JSON: OE_OUTAGE_DATA для Полтави збігається з прямим парсером POE (з точністю до «можливо»).
        let oe = try DtekJSON.parse(Data(contentsOf: dir.appendingPathComponent("dtek-poltava-oe.json")))
        let oe19 = oe.first { $0.date == "2026-11-19" }
        check(oe19?.queues.count == 12 && oe19?.published == "19.11.2026 06:03", "DTEK-JSON Полтава: 12 черг, штамп")
        if let a = oe19?.queues["1.2"], let b = day.queues["1.2"] {
            let offA = a.indices.filter { a[$0] == .off }, offB = b.indices.filter { b[$0] == .off }
            check(offA == offB, "DTEK-JSON і POE: ті самі півгодини без світла")
        }
        let kyiv = try DtekJSON.parse(Data(contentsOf: dir.appendingPathComponent("dtek-kyiv.json")))
        check(kyiv.first?.queues.count == 60, "DTEK-JSON Київ: 60 груп")
        let vin = try DtekJSON.parse(Data(contentsOf: dir.appendingPathComponent("dtek-vinnytsia.json")))
        check(Set(vin.map(\.date)) == ["2026-11-19", "2026-11-20"], "Вінниця: сьогодні й завтра (\(vin.map(\.date).sorted()))")
        check(DtekJSON.halves("first") == [.off, .on] && DtekJSON.halves("msecond") == [.on, .maybe], "розбір половин години")
        check((try? DtekJSON.parse(Data("<html>".utf8))) == nil, "DTEK-JSON: сміття відхиляється")

        // --- YASNO
        let ya = try YasnoJSON.parse(Data(contentsOf: dir.appendingPathComponent("yasno-kyiv.json")))
        check(ya.contains { $0.date == "2026-11-19" && $0.queues.count >= 12 }, "YASNO Київ: сьогоднішній день (\(ya.map(\.date)))")
        let yaTest = try YasnoJSON.parse(Data(#"{"1.1":{"today":{"slots":[{"start":0,"end":450,"type":"NotPlanned"},{"start":450,"end":750,"type":"Definite"},{"start":750,"end":780,"type":"Possible"}],"date":"2026-11-19T00:00:00+02:00","status":"ScheduleApplies"},"tomorrow":{"slots":[],"date":"2026-11-20T00:00:00+02:00","status":"WaitingForSchedule"}}}"#.utf8))
        let r = yaTest.first?.queues["1.1"]
        check(yaTest.count == 1 && r?[14] == .on && r?[15] == .off && r?[24] == .off && r?[25] == .maybe && r?[26] == .on,
              "YASNO: хвилини → півгодини, завтра без графіка пропущено")

        // --- DST: 28.03.2027 у Києві 03:00 → 04:00, доба має 23 години.
        let dstDay = Kyiv.calendar.date(from: DateComponents(year: 2027, month: 3, day: 28))!
        let dstSegs = segments(for: Array(repeating: .on, count: 24) + Array(repeating: .off, count: 24), dayStart: dstDay)
        let nextDay = Kyiv.calendar.date(byAdding: .day, value: 1, to: dstDay)!
        check(dstSegs.count == 2 && Kyiv.hm(dstSegs[1].start) == "12:00" && dstSegs[1].end == nextDay
              && nextDay.timeIntervalSince(dstDay) == 23 * 3600, "DST: 12:00 лишається 12:00 у 23-годинну добу")
        // Швидкий рахунок меж дає те саме, що й календар, у кожну добу року, зокрема в обидва дні переводу годинника.
        func byCalendar(_ slots: [SlotState], _ start: Date) -> [Segment] {
            var out: [Segment] = []
            for (i, state) in slots.enumerated() {
                let a = Kyiv.slotStart(start, i), b = Kyiv.slotStart(start, i + 1)
                guard a < b else { continue }
                if let last = out.last, last.state == state, last.end == a { out[out.count - 1].end = b } else { out.append(Segment(start: a, end: b, state: state)) }
            }
            return out
        }
        let striped: [SlotState] = (0..<48).map { [.on, .off, .maybe][$0 % 3] }
        let year = (0..<366).map { Kyiv.calendar.date(byAdding: .day, value: $0, to: dayStart)! }
        check(year.allSatisfy { segments(for: striped, dayStart: $0) == byCalendar(striped, $0) }, "межі півгодин збігаються з календарем у кожну добу року")
        check(year.filter { Kyiv.slotStart($0, 48).timeIntervalSince($0) != 24 * 3600 }.map(Kyiv.key) == ["2027-03-28", "2027-10-31"], "серед них обидва дні переводу годинника")

        // --- Сповіщення: Дім (Полтава 1.2), попередження за 15 хв і про повернення, о 17:20 19.11.
        var home = Place(name: "Дім", regionId: "poltava", queue: "1.2")
        home.warnBefore = 15; home.notifyOn = true
        let plan = NotificationPlanner.plan(places: [home], stores: ["poltava": store], now: t)
        check(plan.first.map { Kyiv.hm($0.fire) } == "19:15" && plan.first?.title == "Дім: світло вимкнуть о 19:30",
              "попередження за 15 хв до 19:30 (\(plan.map { Kyiv.hm($0.fire) }))")
        check(plan.contains { Kyiv.hm($0.fire) == "22:00" && $0.body.contains("між 22:00 і 22:30") }, "«світло має повернутися» о 22:00")
        check(plan.count == 2, "після 22:30 даних немає — більше нагадувань не вигадуємо")
        check(NotificationPlanner.plan(places: [Place(name: "Батьки", regionId: "poltava", queue: "1.2")], stores: ["poltava": store], now: t).isEmpty,
              "без увімкнених сповіщень — порожньо")

        // --- Налаштування: файл попередньої версії читається, нові поля мають типові значення.
        func settings(_ json: String) -> AppSettings? { try? JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }
        let old = settings(#"{"switchingAsOn":true}"#)
        var expectedOld = AppSettings()
        expectedOld.switchingAsOn = true
        check(old == expectedOld && AppSettings().theme == ThemeID.lamp && old?.themeChosen == false,
              "settings.json без теми: перемикання збережено, тема «Лампа», вибір теми ще не пройдено")
        check(settings("{}") == AppSettings(), "порожній settings.json — типові налаштування")
        let future = settings(##"{"switchingAsOn":true,"theme":"hologram","custom":{"on":"нісенітниця","backdrop":"lava","off":"#102030"}}"##)
        var expectedFuture = AppSettings()
        expectedFuture.switchingAsOn = true
        expectedFuture.custom.off = RGB(0x102030)
        check(future == expectedFuture, "невідома тема й зіпсовані поля не скидають решту налаштувань")
        var mine = AppSettings()
        mine.theme = .custom; mine.themeChosen = true; mine.custom.on = RGB(0x12AB9F); mine.custom.backdrop = .flat; mine.custom.colorTitle = true
        let round = (try? JSONEncoder().encode(mine)).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }
        check(round == mine, "налаштування з власною темою переживають запис і читання")
        check(RGB(hex: "#FFC24A")?.hex == "#FFC24A" && RGB(hex: "ffc24a") == RGB(0xFFC24A) && RGB(hex: "#FFF") == nil, "колір ↔ #RRGGBB")
        let pale = RGB(0xFFF06B).readable(on: .white, contrast: 4.4)
        check(pale.contrast(with: .white) >= 4.4 && abs(pale.hsb.h - RGB(0xFFF06B).hsb.h) < 0.02,
              "блідий колір для тексту на білому темнішає, а відтінок лишається (\(pale.hex))")

        // --- Повернення світла за 15 хв: 21:45 замість 22:00.
        var home2 = Place(name: "Дім", regionId: "poltava", queue: "1.2")
        home2.notifyOn = true; home2.returnLead = 15
        let plan2 = NotificationPlanner.plan(places: [home2], stores: ["poltava": store], now: t)
        check(plan2.count == 1 && Kyiv.hm(plan2[0].fire) == "21:45" && plan2[0].title == "Дім: світло повернеться о 22:00",
              "повернення світла: нагадування за 15 хв (\(plan2.map { Kyiv.hm($0.fire) }))")

        // --- Нова версія: новинами стають лише пункти списку; перша перевірка за день іде до релізу, решта до репозиторію.
        let release = Release(version: "2.0", notes: "## Світло 2.0\n\n- Перше.\n- Друге.\n\nДрібниці.")
        check(release.news == ["Перше.", "Друге."] && Release(version: "2.0", notes: nil).news.isEmpty, "новини беруться зі списку")
        check(ReleaseFeed.url(lastCounted: nil, now: t) == ReleaseFeed.ofRelease
              && ReleaseFeed.url(lastCounted: t.addingTimeInterval(-60), now: t) == ReleaseFeed.ofRepository
              && ReleaseFeed.url(lastCounted: t.addingTimeInterval(-26 * 3600), now: t) == ReleaseFeed.ofRelease, "реліз рахується раз на день")

        print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
