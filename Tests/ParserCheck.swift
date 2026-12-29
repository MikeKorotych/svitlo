import Foundation

// Запуск: ./Tests/run-parser-check.sh
@main struct ParserCheck {
    static func main() async throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        var failures = 0
        func check(_ cond: Bool, _ msg: String) { if !cond { failures += 1; print("FAIL:", msg) } else { print("ok:", msg) } }
        func at(_ day: Int, _ hour: Int, _ minute: Int, month: Int = 11) -> Date {
            Kyiv.calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
        }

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
              "без увімкнених нагадувань — порожньо")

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

        // --- Вечірня відповідь обленерго: дві таблиці, кожна зі своєю датою.
        let evening = try String(contentsOf: dir.appendingPathComponent("2026-12-15-two-days.html"), encoding: .utf8)
        let both = try ScheduleParser.parseAll(html: evening, requested: "2026-12-15")
        check(both.map(\.date) == ["2026-12-15", "2026-12-16"] && both.map(\.published) == ["15 грудня 2026 21:45", "15 грудня 2026 20:55"],
              "дві таблиці: дати й позначки часу (\(both.map { "\($0.date) \($0.published ?? "")" }))")
        check(both.allSatisfy { $0.queues.count == 12 } && both[0].queues["1.2"] != both[1].queues["1.2"], "дві таблиці: черги різних діб не змішалися")
        check((try? ScheduleParser.parseAll(html: evening.replacingOccurrences(of: "16 грудня 2026 року", with: "15 грудня 2026 року"), requested: "2026-12-15")) == nil
              && (try? ScheduleParser.parseAll(html: evening, requested: "2026-12-17")) == nil, "дві таблиці однієї дати або не та дата — відмова")
        check(try ScheduleParser.parseAll(html: html, requested: "2026-11-19") == [day] && ScheduleParser.parseAll(html: "", requested: "x").isEmpty, "одна таблиця й порожня відповідь")

        // --- Позначки часу трьох джерел.
        let five = at(29, 5, 4, month: 12)
        check(Fmt.stamp("29 грудня 2026 05:04") == five && Fmt.stamp("29.12.2026 05:04") == five && Fmt.stamp("2026-12-29T03:04:00+00:00") == five
              && Fmt.stamp("колись") == nil && Fmt.stamp(nil) == nil, "позначки часу обленерго, наборів і YASNO")

        // --- YASNO: екстрені відключення. Порожні слоти не означають «світло весь день».
        let emergency = try YasnoJSON.parse(Data(#"{"1.1":{"today":{"slots":[],"date":"2026-11-19T00:00:00+02:00","status":"EmergencyShutdowns"},"tomorrow":{"slots":[],"date":"2026-11-20T00:00:00+02:00","status":"WaitingForSchedule"}},"2.1":{"today":{"slots":[],"date":"2026-11-19T00:00:00+02:00","status":"ScheduleApplies"}}}"#.utf8))
        var kyivStore = ScheduleStore()
        kyivStore.days["2026-11-19"] = emergency.first
        let stopped = kyivStore.status(queue: "1.1", at: t, switchingAsOn: false), usual = kyivStore.status(queue: "2.1", at: t, switchingAsOn: false)
        check(emergency.count == 1 && stopped.current == nil && stopped.isEmergency && stopped.todayNote == DaySchedule.emergencyNote, "екстрені відключення: графік не діє")
        check(usual.current?.state == .on && !usual.isEmergency, "група, для якої графік діє, показана за графіком")
        check(emergency.first?.queueNames == ["1.1", "2.1"], "черга без чинного графіка лишається у виборі черг")
        func oneDay(_ rest: String) -> String { #"{"1.1":{"today":{"date":"2026-11-19T00:00:00+02:00",\#(rest)}}}"# }
        func parsed(_ json: String) -> [DaySchedule]? { try? YasnoJSON.parse(Data(json.utf8)) }
        check(["{}", #"{"error":"temporarily unavailable"}"#, #"{"1.1":{}}"#, oneDay(#""slots":[],"status":"SomethingNew""#), oneDay(#""status":"ScheduleApplies""#)].allSatisfy { parsed($0) == nil },
              "збій і незнайомий статус без слотів — помилка, а не «світло весь день»")
        check(parsed(oneDay(#""status":"EmergencyShutdowns""#))?.first?.emergency == ["1.1"], "екстрені без слотів узагалі")
        check(parsed(oneDay(#""slots":[{"start":840,"end":1020,"type":"Definite"}],"status":"SomethingNew""#))?.first?.queues["1.1"]?[28] == .off, "незнайомий статус зі слотами читаємо")

        // --- Копія Полтаваобленерго в OE_OUTAGE_DATA: година «пів години без світла, далі перемикання» серед світла.
        func hour(_ i: Int, _ value: String, next: String = "yes", isPoeCopy: Bool = true) throws -> [SlotState]? {
            let hours = (1...24).map { "\"\($0)\":\"\($0 == i ? value : $0 == i + 1 ? next : "yes")\"" }.joined(separator: ",")
            let row = try DtekJSON.parse(Data("{\"fact\":{\"data\":{\"1798495200\":{\"GPV1.2\":{\(hours)}}}}}".utf8), isPoeCopy: isPoeCopy).first?.queues["1.2"]
            return row.map { Array($0[(2 * i - 2)..<(2 * i)]) }
        }
        check(try hour(8, "msecond") == [.off, .maybe] && hour(8, "msecond", next: "mfirst") == [.on, .maybe] && hour(8, "second") == [.on, .off],
              "самотнє перемикання буває лише після відключення")
        check(try hour(8, "msecond", isPoeCopy: false) == [.on, .maybe], "в інших наборах msecond означає рівно те, що написано")

        // --- Джерело мовчить: запасне не вдає, що графік змінили.
        func answer(_ off: Range<Int>, _ stamp: String) -> DaySchedule {
            DaySchedule(date: "2026-11-19", queues: ["1.2": (0..<48).map { off.contains($0) ? .off : .on }], note: "", published: stamp)
        }
        func asked(_ region: String, _ store: ScheduleStore, _ answers: [Source: DaySchedule], at now: Date? = nil) async -> (store: ScheduleStore, hasAnswer: Bool) {
            await SharedStore.refresh(Regions.byId(region)!, from: store, now: now ?? t) { source, _ in
                guard let day = answers[source] else { throw URLError(.timedOut) }
                return ([day], day.published)
            }
        }
        func refreshed(_ region: String, _ store: ScheduleStore, _ answers: [Source: DaySchedule]) async -> ScheduleStore { await asked(region, store, answers).store }
        let poltava = Regions.byId("poltava")!.sources, city = Regions.byId("kyiv")!.sources
        let own = await refreshed("poltava", ScheduleStore(), [poltava[0]: answer(20..<24, "19 листопада 2026 06:03")])
        check(own.sourceName == "poe.pl.ua" && own.days["2026-11-19"]?.source == "poe.pl.ua" && !own.lastAttemptFailed, "основне джерело відповіло")
        let copy = await refreshed("poltava", own, [poltava[1]: answer(20..<23, "19.11.2026 06:03")])
        check(copy.days == own.days && copy.sourceName == "poe.pl.ua" && copy.fetchedAt == t, "копія з тією самою позначкою часу графіка не міняє")
        let newer = await refreshed("poltava", own, [poltava[1]: answer(20..<23, "19.11.2026 09:00")])
        check(newer.days["2026-11-19"]?.queues["1.2"]?[23] == .on && newer.sourceName == "OE_OUTAGE_DATA (GitHub)", "новіша копія міняє")
        let back = await refreshed("poltava", newer, [poltava[0]: answer(20..<24, "19 листопада 2026 09:00")])
        check(back.sourceName == "poe.pl.ua" && back.days["2026-11-19"]?.queues["1.2"]?[23] == .off, "основне джерело повернулося — графік знову його")
        check(ScheduleChange.find(queue: "1.2", known: newer.days, new: back.days, now: dayStart).isEmpty, "та сама позначка з іншого джерела — тиша")
        let yasno = await refreshed("kyiv", ScheduleStore(), [city[0]: answer(0..<0, "2026-11-19T06:00:00+02:00")])
        let foreign = await asked("kyiv", yasno, [city[1]: answer(20..<30, "19.11.2026 12:00")])
        check(foreign.store.days == yasno.days && foreign.store.sourceName == "yasno.ua", "запасне для Києва рахує інакше й дня YASNO не затирає")
        let lagging = await asked("poltava", own, [poltava[1]: answer(20..<23, "18.11.2026 22:00")])
        check(foreign.store.lastAttemptFailed && lagging.store.lastAttemptFailed && lagging.store.days == own.days, "запасне, що рахує інакше або відстало, не вдає, що графік перевірено")
        let nobody = await asked("poltava", own, [:])
        check(foreign.hasAnswer && lagging.hasAnswer && !nobody.hasAnswer, "але відповідь є відповідь: темп перевірок не падає")
        var ahead = answer(20..<30, "19.11.2026 20:00")
        ahead.date = "2026-11-20"
        let hiccup = await refreshed("kyiv", yasno, [city[1]: ahead])
        check(hiccup.days == yasno.days, "збій YASNO не додає завтрашнього графіка із запасного")
        var unpublished = yasno
        unpublished.days = [:]
        let soon = await asked("kyiv", unpublished, [city[1]: answer(20..<30, "19.11.2026 12:00")], at: t.addingTimeInterval(60))
        let long = await asked("kyiv", unpublished, [city[1]: answer(20..<30, "19.11.2026 12:00")], at: t.addingTimeInterval(3700))
        check(soon.store.days.isEmpty && long.store.sourceName == "outage-data-ua (GitHub)" && !long.store.lastAttemptFailed, "запасне заступає YASNO, лише коли той мовчить понад годину")
        // --- Екстрені скасували, а графіка на завтра ще немає: YASNO дня не називає, і позначка на ньому не лишається.
        var paused = yasno
        for date in ["2026-11-19", "2026-11-20"] {
            paused.days[date] = DaySchedule(date: date, queues: [:], note: "", emergency: ["1.2"], source: "yasno.ua")
        }
        let lifted = await refreshed("kyiv", paused, [city[0]: answer(20..<24, "2026-11-19T12:00:00+02:00")])
        check(lifted.days.keys.sorted() == ["2026-11-19"] && lifted.days["2026-11-19"]?.isEmergency("1.2") == false, "екстрені скінчилися: день без графіка їх більше не тримає (\(lifted.days.keys.sorted()))")
        let mute = await refreshed("kyiv", paused, [city[1]: answer(20..<24, "19.11.2026 12:00")])
        check(mute.days == paused.days, "запасне екстрених не скасовує")
        let only = await refreshed("kyiv", ScheduleStore(), [city[1]: answer(20..<30, "19.11.2026 12:00")])
        let later = await refreshed("kyiv", only, [city[1]: answer(20..<32, "19.11.2026 13:00")])
        check(only.sourceName == "outage-data-ua (GitHub)" && later.days["2026-11-19"]?.queues["1.2"]?[31] == .off, "лише запасне: воно ж і оновлює свій графік")
        let silent = await refreshed("poltava", own, [:])
        var repeated = own
        (repeated.fetchedAt, repeated.sourceUpdated) = (t.addingTimeInterval(60), "19 листопада 2026 09:00")
        repeated.days["2026-11-19"]?.published = "19 листопада 2026 09:00"
        check(repeated.unstamped == own.unstamped && newer.unstamped != own.unstamped, "сама лише нова позначка часу — не новина")
        check(silent.lastAttemptFailed && silent.days == own.days && silent.fetchedAt == own.fetchedAt, "усі мовчать: графік і час перевірки ті самі")

        // --- Місця, збережені версією 1.1.1: без нового поля вони читаються, а про зміни програма каже.
        let saved = try JSONDecoder().decode([Place].self, from: Data(#"[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"Дім","symbol":"house.fill","regionId":"poltava","queue":"1.2","warnBefore":15,"notifyOn":true}]"#.utf8))
        check(saved.first?.warnBefore == 15 && saved.first?.tellsChanges == true, "places.json від 1.1.1 читається")
        check((try? JSONDecoder().decode(ScheduleStore.self, from: Data(#"{"days":{"2026-11-19":{"date":"2026-11-19","queues":{"1.2":[1,2,3]},"note":""}},"lastAttemptFailed":false}"#.utf8)))?.days.count == 1, "кеш від 1.1.1 читається")

        // --- Зміни графіка: ті самі приклади, що й у мобільному «Світлі».
        typealias Days = [String: DaySchedule]
        func changes(_ known: Days, _ new: Days, _ queue: String = "1.2", at now: Date? = nil) -> [ScheduleChange] { ScheduleChange.find(queue: queue, known: known, new: new, now: now ?? t) }
        func with(_ slots: [Int: SlotState]) -> Days {
            var changed = day
            for (i, state) in slots { changed.queues["1.2"]![i] = state }
            return [day.date: changed]
        }
        let known: Days = [day.date: day]
        var restamped = day
        (restamped.published, restamped.note) = ("19 листопада 2026 09:00", "інший текст")
        check(changes(known, known).isEmpty && changes(known, [day.date: restamped]).isEmpty, "без змін або сама лише позначка часу — тиша")
        var following = day
        following.date = "2026-11-20"
        check(changes(known, [day.date: day, following.date: following]) == [ScheduleChange(day: "2026-11-20", title: "Графік на завтра вже є", body: "4 відключення, загалом 12 год 30 хв без світла.")], "опубліковано графік на завтра")
        let longer = changes(known, with([38: .off]))
        check(longer.count == 1 && longer[0].title == "Графік на сьогодні змінився" && longer[0].body == "Тепер без світла 19:00–22:00 (було 19:30–22:00).", "відключення почнеться раніше (\(longer))")
        let firstMaybe = day.queues["1.2"]!.firstIndex(of: .maybe)!
        check(changes(known, with([firstMaybe: .on])).isEmpty && changes(known, with([38: .off]), "3.1").isEmpty, "саме лише перемикання або чужа черга — тиша")
        check(changes([day.date: day, following.date: following], [:]).isEmpty, "день зник із відповіді — тиша")

        func outage(_ end: Int, from start: Int = 25, maybe: Int? = nil) -> Days {
            var slots = (0..<48).map { (start..<end).contains($0) ? SlotState.off : .on }
            if let maybe { slots[maybe] = .maybe }
            return [day.date: DaySchedule(date: day.date, queues: ["1.2": slots], note: "")]
        }
        let noon = at(19, 15, 30)
        func texts(_ from: Int, _ to: Int) -> [String] { changes(outage(from), outage(to), at: noon).flatMap { [$0.title, $0.body] } }
        check(texts(31, 32) == ["Світло буде на 30 хв пізніше", "Увімкнення перенесли з 15:30 на 16:00."], "відключення продовжили (\(texts(31, 32)))")
        check(texts(34, 32) == ["Світло буде на годину раніше", "Увімкнення перенесли з 17:00 на 16:00."], "світло дадуть раніше")
        check(texts(32, 25) == ["Відключення скасували 💛", "З 12:30 до 16:00 світло має бути."], "відключення скасували")
        check(texts(25, 32) == ["Додали відключення на сьогодні", "Без світла з 12:30 до 16:00."], "відключення додали")
        check(texts(29, 30).isEmpty, "змінилося лише минуле — тиша")
        check(changes(outage(31, maybe: 31), outage(32, maybe: 32), at: noon).first?.title == "Світло буде на 30 хв пізніше", "перемикання поруч не заважає впізнати продовження")
        // 29 грудня о 05:04 у черзі 1.2 прибрали ранкове відключення.
        let morning = changes(outage(15, from: 12), outage(12, from: 12), at: at(19, 5, 4))
        check(morning.map(\.title) == ["Відключення скасували 💛"] && morning.map(\.body) == ["З 06:00 до 07:30 світло має бути."], "ранкове відключення скасували")

        let evening22 = at(15, 22, 6, month: 12), without: Days = ["2026-12-15": both[0]], full: Days = ["2026-12-15": both[0], "2026-12-16": both[1]]
        check(changes(without, full, at: evening22).map { [$0.title, $0.body] } == [["Графік на завтра вже є", "4 відключення, загалом 11 год без світла."]], "Полтава 15.12 о 22:06: завтрашній графік")

        // --- Екстрені відключення: кажемо раз, а потім про те, що графік знову діє.
        let off = kyivStore.days, on: Days = [day.date: DaySchedule(date: day.date, queues: ["1.1": Array(repeating: .on, count: 48)], note: "")]
        check(changes(on, off, "1.1").map { [$0.title, $0.body] } == [["Екстрені відключення", "Графік зараз не діє: світло можуть вимкнути будь-коли."]] && changes(off, off, "1.1").isEmpty
              && changes([:], off, "1.1").count == 1, "графік перестав діяти")
        check(changes(off, on, "1.1").map { [$0.title, $0.body] } == [["Графік на сьогодні знову діє", "Відключень не заплановано."]], "графік знову діє")
        check(changes([:], ["2026-11-20": DaySchedule(date: "2026-11-20", queues: [:], note: "", emergency: ["1.1"])], "1.1").isEmpty, "екстрені відключення на завтра — тиша")

        // --- Кому казати: про однакову чергу раз, і лише тому, хто хоче знати.
        var muted = Place(name: "Дача", regionId: "poltava", queue: "1.2")
        muted.notifyChanges = false
        let twin = Place(name: "Батьки", regionId: "poltava", queue: "1.2"), other = Place(name: "Робота", regionId: "poltava", queue: "3.1")
        let news = ScheduleChange.news(for: [muted, home, twin, other], known: without, new: full, now: evening22)
        check(news.map { $0.place.name } == ["Дім", "Робота"], "одна черга — одне сповіщення (\(news.map { $0.place.name }))")

        check([0, 1, 2, 3, 5, 6, 40].map(WatchPace.pause) == [60, 30, 60, 120, 480, 600, 600], "щохвилини, а після збоїв дедалі рідше")

        // --- Нова версія: новинами стають лише пункти списку; перша перевірка за день іде до релізу, решта до репозиторію.
        let release = Release(version: "2.0", notes: "## Світло 2.0\n\n- Перше.\n- Друге.\n\nДрібниці.")
        check(release.news == ["Перше.", "Друге."] && Release(version: "2.0", notes: nil).news.isEmpty, "новини беруться зі списку")
        check(ReleaseFeed.url(lastCounted: nil, now: t) == ReleaseFeed.ofRelease
              && ReleaseFeed.url(lastCounted: t.addingTimeInterval(-60), now: t) == ReleaseFeed.ofRepository
              && ReleaseFeed.url(lastCounted: t.addingTimeInterval(-26 * 3600), now: t) == ReleaseFeed.ofRelease, "реліз рахується раз на день")

        // --- Програму замінили новою версією, поки процес віджета працює.
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), info = bundle.appendingPathComponent("Contents/Info.plist")
        try FileManager.default.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
        func put(_ build: String) throws { try PropertyListSerialization.data(fromPropertyList: ["CFBundleVersion": build], format: .binary, options: 0).write(to: info) }
        try put("5")
        let running = RunningBuild(of: bundle)
        let before = running.isReplaced
        try FileManager.default.removeItem(at: info)
        let during = running.isReplaced
        try put("6")
        check(!before && !during && running.isReplaced && !RunningBuild(of: bundle).isReplaced, "старий процес віджета бачить, що його замінили")
        try FileManager.default.removeItem(at: bundle)

        print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
