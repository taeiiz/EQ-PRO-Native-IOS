import SwiftUI

enum AccentChoice: String, CaseIterable, Identifiable {
    case green, cyan, amber, magenta, red, blue
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .green: return Color.green
        case .cyan: return Color(red: 0.0, green: 0.82, blue: 0.95)
        case .amber: return Color(red: 1.0, green: 0.70, blue: 0.10)
        case .magenta: return Color(red: 0.95, green: 0.25, blue: 0.75)
        case .red: return Color(red: 1.0, green: 0.30, blue: 0.30)
        case .blue: return Color(red: 0.30, green: 0.55, blue: 1.0)
        }
    }

    var thai: String {
        switch self {
        case .green: return "เขียว"
        case .cyan: return "ฟ้าน้ำทะเล"
        case .amber: return "เหลืองอำพัน"
        case .magenta: return "ชมพูม่วง"
        case .red: return "แดง"
        case .blue: return "น้ำเงิน"
        }
    }
}

enum BackgroundChoice: String, CaseIterable, Identifiable {
    case black, charcoal, navy, forest
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .black: return Color.black
        case .charcoal: return Color(white: 0.07)
        case .navy: return Color(red: 0.02, green: 0.04, blue: 0.10)
        case .forest: return Color(red: 0.01, green: 0.06, blue: 0.03)
        }
    }

    var thai: String {
        switch self {
        case .black: return "ดำสนิท"
        case .charcoal: return "เทาเข้ม"
        case .navy: return "น้ำเงินเข้ม"
        case .forest: return "เขียวเข้ม"
        }
    }
}

/// Current colors. Views read these while drawing; `ThemeStore.revision` makes them redraw after a change.
enum Theme {
    static var accent: Color = AccentChoice.green.color
    static var background: Color = BackgroundChoice.black.color
}

@MainActor
final class ThemeStore: ObservableObject {
    @Published var accent: AccentChoice {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "eqpro.theme.accent"); apply() }
    }
    @Published var background: BackgroundChoice {
        didSet { UserDefaults.standard.set(background.rawValue, forKey: "eqpro.theme.background"); apply() }
    }
    /// Bumped on every change; the root view uses it as its identity so everything redraws.
    @Published private(set) var revision = 0

    init() {
        accent = AccentChoice(rawValue: UserDefaults.standard.string(forKey: "eqpro.theme.accent") ?? "") ?? .green
        background = BackgroundChoice(rawValue: UserDefaults.standard.string(forKey: "eqpro.theme.background") ?? "") ?? .black
        Theme.accent = accent.color
        Theme.background = background.color
    }

    private func apply() {
        Theme.accent = accent.color
        Theme.background = background.color
        revision += 1
    }
}

/// Version information shown in Settings, INFO and the diagnostics report.
enum BuildInfo {
    /// Both values are replaced by the build workflow; local builds keep these defaults.
    static let commit = "local"
    static let builtAt = "local build"

    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.5.0"
    }

    static var build: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    static var short: String { "v\(version) (build \(build))" }
    static var detail: String { "\(short) • \(commit) • \(builtAt)" }
}

struct ChangeEntry: Identifiable {
    let id: String
    let date: String
    let notes: [String]
}

enum ChangeLog {
    static let entries: [ChangeEntry] = [
        ChangeEntry(id: "1.5.0", date: "25 ธ.ค. 2569", notes: [
            "แก้เพลงหยุดเองเมื่อเส้นทางเสียงเปลี่ยน (บลูทูธต่อ/ตัด, เปลี่ยน sample rate): engine เริ่มใหม่แล้วเล่นต่อจากตำแหน่งเดิม ถ้าอุปกรณ์เสียงหายไปจะหยุดชั่วคราวแทนเปิดลำโพงเครื่อง",
            "เล่นต่อเองหลังสายเรียกเข้า/การขัดจังหวะจบ",
            "SOLO ดังขึ้น: ชดเชยความดัง +12 dB (ปรับ 0–24 dB) พร้อมตัวจำกัดนุ่ม LED จึงขึ้นตามย่านที่ฟัง",
            "กราฟสเปกตรัมเปลี่ยนรูปแบบได้ 6 แบบ (LED/แท่ง/เส้น/พื้นที่/สะท้อน/จุด) กดปุ่มมุมขวาบนของกราฟ",
            "แถบภาพรวม EQ ย้ายมาไว้ใต้แถวตัวเลขความถี่ของเฟเดอร์",
            "ตั้งค่าเพิ่ม: เปิด/ปิดคำแปลไทย, ความละเอียด LED, ความสูงเฟเดอร์, กันหน้าจอดับ, สั่นเมื่อรีเซ็ต, แท็บเริ่มต้น, ซ่อน/แสดงแท็บ, รีเซ็ตทั้งหมด",
            "แก้ปุ่มที่ขอบโค้งทับตัวอักษร (เพิ่มระยะขอบในปุ่ม)",
            "ลบโค้ดซ้ำใน ContentView ที่เกิดจากการแก้ส่วนหัวรอบก่อน"
        ]),
        ChangeEntry(id: "1.4.0", date: "24 ธ.ค. 2569", notes: [
            "แผง EQ ยาวขึ้น (เฟเดอร์สูง 250 จุด) มี LED สดแยกทุกความถี่ และแถบปรับละเอียด ±3 dB",
            "แถบภาพรวมเส้นโค้ง EQ ย้ายไปอยู่ด้านล่างของแผง EQ",
            "RTA: เส้นกราฟก่อนปรับ/หลังปรับ พร้อมไฮไลต์ช่วงความถี่ที่ต่างกัน",
            "สเปกตรัมบอกความถี่สูงสุด ระดับ dB และย่าน (เบส/กลาง/แหลม) พร้อมแกนความถี่",
            "สไลเดอร์ความถี่ใช้สเกล log (ช่วงต่ำไม่ไวเกินไป) เลื่อนนิ้วออกจากราง = ปรับละเอียดขึ้น",
            "ดับเบิลแตะลูกกลมสีขาวเพื่อรีเซ็ตค่า (EQ, สไลเดอร์ทุกตัว, จุดบนกราฟ PARAM)",
            "ปุ่มเล่น/หยุดและชื่อเพลงบนแถบด้านบน",
            "LISTEN ซ้าย/ขวาแยกลำโพงจริง (มีตัวเลือกส่งออกทั้งสองข้าง)",
            "ปุ่มตั้งค่า: ธีมสี/พื้นหลัง, ดีเลย์ภาพ-มิเตอร์, ความเร็วอัปเดต, ข้อมูลเวอร์ชัน",
            "ลดการใช้ CPU: คำนวณสเปกตรัมเฉพาะตอนมีหน้าจอที่ดูอยู่ และหยุดเมื่อแอปไม่ได้เปิดอยู่"
        ]),
        ChangeEntry(id: "1.3.0", date: "24 ธ.ค. 2569", notes: [
            "แก้ error -10868 ตอนเปิดเพลง: ต่อสายเอฟเฟกต์ด้วยฟอร์แมตเดียวกัน และมีโหมดสำรองเล่นตรง",
            "นำเข้าไฟล์ด้วยหน้าต่างเลือกไฟล์ของ UIKit พร้อม log ทุกขั้น"
        ]),
        ChangeEntry(id: "1.2.0", date: "23 ธ.ค. 2569", notes: [
            "EQ แบบเฟเดอร์ใหม่ + SOLO/MUTE ต่อย่าน",
            "แท็บ 2 บรรทัด คำแปลไทย LED สเปกตรัม DIAGNOSTICS"
        ]),
        ChangeEntry(id: "1.1.0", date: "21 ธ.ค. 2569", notes: [
            "คิวเพลง Auto DJ แชร์พรีเซ็ตด้วย QR ไอคอนและกราฟิกใหม่"
        ]),
        ChangeEntry(id: "1.0.0", date: "20 ธ.ค. 2569", notes: [
            "รุ่นแรก: DSP แยกซ้าย/ขวา, Crossover LR4, 100 พรีเซ็ต TDK"
        ])
    ]
}
