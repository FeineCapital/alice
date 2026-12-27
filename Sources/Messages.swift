import Contacts
import Foundation
import SQLite3

/// Reads chat.db (Full Disk Access) and sends through the Messages app.
enum Messages {
    static var dbPath = NSHomeDirectory() + "/Library/Messages/chat.db"
    struct Person { let name: String; let handle: String }

    private static func query(_ sql: String, _ args: [String] = []) throws -> [[String: Any]] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db); throw Failure("I need Full Disk Access to read messages. Turn on Alice in System Settings, Privacy & Security, Full Disk Access.")
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 1000)
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { throw Failure("Messages couldn't be read: \(String(cString: sqlite3_errmsg(db)))") }
        defer { sqlite3_finalize(st) }
        for (i, a) in args.enumerated() { sqlite3_bind_text(st, Int32(i + 1), a, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        var rows: [[String: Any]] = []
        while sqlite3_step(st) == SQLITE_ROW {
            var r: [String: Any] = [:]
            for c in 0..<sqlite3_column_count(st) {
                let n = String(cString: sqlite3_column_name(st, c))
                switch sqlite3_column_type(st, c) {
                case SQLITE_INTEGER: r[n] = Int(sqlite3_column_int64(st, c))
                case SQLITE_TEXT: r[n] = String(cString: sqlite3_column_text(st, c))
                case SQLITE_BLOB: if let p = sqlite3_column_blob(st, c) { r[n] = Data(bytes: p, count: Int(sqlite3_column_bytes(st, c))) }
                default: break
                }
            }
            rows.append(r)
        }
        return rows
    }

    /// Newer macOS keeps the text only in a typedstream blob.
    static func decode(_ d: Data) -> String? {
        guard let r = d.range(of: Data("NSString".utf8)) else { return nil }
        let b = [UInt8](d[r.upperBound...])
        guard let plus = b.prefix(12).firstIndex(of: 0x2B), plus + 1 < b.count else { return nil }
        var i = plus + 1, n = Int(b[i])
        if n == 0x81, i + 2 < b.count { n = Int(b[i + 1]) | Int(b[i + 2]) << 8; i += 2 }
        else if n == 0x82, i + 4 < b.count { n = Int(b[i + 1]) | Int(b[i + 2]) << 8 | Int(b[i + 3]) << 16 | Int(b[i + 4]) << 24; i += 4 }
        i += 1
        guard n >= 0, i + n <= b.count else { return nil }
        return String(decoding: b[i..<(i + n)], as: UTF8.self)
    }

    static func digits(_ s: String) -> String { String(s.filter(\.isNumber).suffix(10)) }

    static func find(_ who: String) async throws -> [Person] {
        let t = who.trimmingCharacters(in: .whitespaces)
        if t.contains("@") || digits(t).count >= 7 { return [Person(name: t, handle: t.contains("@") ? t : (t.hasPrefix("+") ? "+" : "") + t.filter(\.isNumber))] }
        let store = CNContactStore()
        guard (try? await store.requestAccess(for: .contacts)) == true else { throw Failure("I need Contacts access to find \(who). Turn on Alice in System Settings, Privacy & Security, Contacts.") }
        let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactOrganizationNameKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey] as [CNKeyDescriptor]
        let found = try store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: t), keysToFetch: keys)
        var out: [Person] = []
        for c in found {
            let n = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            for h in c.phoneNumbers.map({ $0.value.stringValue }) + c.emailAddresses.map({ $0.value as String }) { out.append(Person(name: n.isEmpty ? c.organizationName : n, handle: h)) }
        }
        return out
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.contains("@") || b.contains("@") ? a.lowercased() == b.lowercased() : !digits(a).isEmpty && digits(a) == digits(b)
    }

    /// Resolves a name to one person, preferring the number already used in Messages.
    static func resolve(_ who: String) async throws -> (person: Person, chat: String?) {
        let all = try await find(who)
        guard !all.isEmpty else { throw Failure("No contact named \(who).") }
        let chats = (try? query("select c.guid g, h.id h, max(m.date) d from chat c join chat_handle_join chj on chj.chat_id=c.ROWID join handle h on h.ROWID=chj.handle_id join chat_message_join cmj on cmj.chat_id=c.ROWID join message m on m.ROWID=cmj.message_id where c.style=45 group by c.ROWID order by d desc limit 400")) ?? []
        var used: [(Person, String)] = []
        for c in chats {
            let h = c["h"] as? String ?? ""
            if let p = all.first(where: { same($0.handle, h) }) { used.append((Person(name: p.name, handle: h), c["g"] as? String ?? "")) }
        }
        let names = Set((used.isEmpty ? all : used.map(\.0)).map(\.name))
        if names.count > 1, !names.contains(where: { $0.lowercased() == who.lowercased() }) { throw Failure("More than one match: \(names.sorted().prefix(6).joined(separator: ", ")). Ask the user which one.") }
        let pick = names.first(where: { $0.lowercased() == who.lowercased() }) ?? names.first!
        if let u = used.first(where: { $0.0.name == pick }) { return (u.0, u.1) }
        return (all.first { $0.name == pick }!, nil)
    }

    static func read(_ who: String?) async throws -> String {
        var sql = "select m.text t, m.attributedBody b, m.is_from_me me, m.is_read rd, h.id h, c.display_name dn, datetime(m.date/1000000000+978307200,'unixepoch','localtime') d from message m left join handle h on h.ROWID=m.handle_id left join chat_message_join j on j.message_id=m.ROWID left join chat c on c.ROWID=j.chat_id where m.associated_message_type=0 "
        var args: [String] = []
        if let who {
            let p = try await resolve(who).person
            if p.handle.contains("@") { sql += "and c.chat_identifier=? "; args = [p.handle] } else { sql += "and c.chat_identifier like ? "; args = ["%" + digits(p.handle)] }
        }
        let rows = try query(sql + "order by m.date desc limit 25", args)
        if rows.isEmpty { return "No messages." }
        return rows.reversed().map { r in
            let t = (r["t"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (r["b"] as? Data).flatMap(decode) ?? "(attachment)"
            let me = r["me"] as? Int == 1
            let from = me ? "Me" : (r["h"] as? String ?? "?")
            let grp = (r["dn"] as? String).flatMap { $0.isEmpty ? nil : " in \($0)" } ?? ""
            return "\(r["d"] ?? "") \(from)\(grp)\(!me && r["rd"] as? Int == 0 ? " (unread)" : ""): \(t.prefix(500))"
        }.joined(separator: "\n")
    }

    static func send(_ p: Person, chat: String?, _ text: String) async throws {
        #if TESTCLI
        print("WOULD SEND to", p.handle, "text:", text); return     // tests never send anything
        #else
        let since = (try? query("select max(ROWID) r from message").first?["r"] as? Int) ?? nil
        if let chat, !chat.isEmpty {
            try await Mac.osa("on run argv\ntell application \"Messages\" to send (item 1 of argv) to chat id (item 2 of argv)\nend run", [text, chat])
        } else {
            try await Mac.osa("on run argv\ntell application \"Messages\"\nset s to 1st account whose service type = iMessage\nsend (item 1 of argv) to participant (item 2 of argv) of s\nend tell\nend run", [text, p.handle])
        }
        guard let since else { return }
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if let r = try? query("select error e, is_sent s from message where is_from_me=1 and ROWID>\(since) order by ROWID desc limit 1").first {
                if let e = r["e"] as? Int, e != 0 { throw Failure("Messages couldn't deliver that to \(p.name).") }
                if r["s"] as? Int == 1 { return }
            }
        }
        #endif
    }
}
