import Foundation
import Combine

/// The three interface languages the home/active-session screens support,
/// switchable at runtime from the language picker (see the design's
/// language dropdown on screen "01 Ulanish").
enum AppLanguage: String, CaseIterable, Identifiable {
    case uz, ru, en

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .uz: return "O'zbekcha"
        case .ru: return "Русский"
        case .en: return "English"
        }
    }

    var code: String {
        switch self {
        case .uz: return "UZ"
        case .ru: return "RU"
        case .en: return "EN"
        }
    }
}

final class LocalizationManager: ObservableObject {
    private static let defaultsKey = "litedesk.language"

    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.defaultsKey) }
    }

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.defaultsKey), let saved = AppLanguage(rawValue: raw) {
            language = saved
        } else {
            language = .en
        }
    }

    func t(_ key: LocalizedKey) -> String {
        LocalizedStrings.table[key]?[language] ?? LocalizedStrings.table[key]?[.uz] ?? key.rawValue
    }
}

/// One case per user-facing string on the home and active-session screens.
enum LocalizedKey: String {
    case appTagline
    case myAddressTitle
    case myAddressSubtitle
    case connectionAddressLabel
    case copyButton
    case shareButton
    case newAddressButton
    case tunnelStarting
    case connectTitle
    case connectSubtitle
    case connectionCodeLabel
    case connectionCodePlaceholder
    case connectButton
    case connectingButton
    case connectHint
    case codeInvalidError
    case codeNotFoundError
    case codeRateLimitedError
    case rendezvousUnavailableError
    case connectErrorPrefix
    case connectedBadge
    case pingLabel
    case fpsLabel
    case sessionEndButton
    case timeLabel
    case monitoringTitle
    case trafficLabel
    case screenRecordingRelaunchMessage
    case relaunchButton
    case connectionRequestTitle
    case connectionRequestMessage
    case connectionRequestFromLabel
    case approveConnectionButton
    case declineConnectionButton
    case menuAbout
    case menuHide
    case menuHideOthers
    case menuShowAll
    case menuQuit
    case menuEdit
    case menuUndo
    case menuRedo
    case menuCut
    case menuCopy
    case menuPaste
    case menuSelectAll
    case menuWindow
    case menuMinimize
    case menuZoom
    case menuClose
    case moveToApplicationsTitle
    case applicationsFolder
    case movingToApplications
    case movedRelaunching
    case notNowButton
    case moveToApplicationsFailed
    case relaunchPromptTitle
    case relaunchPromptMessage
}

enum LocalizedStrings {
    static let table: [LocalizedKey: [AppLanguage: String]] = [
        .appTagline: [
            .uz: "Internet orqali masofadan boshqarish",
            .ru: "Удалённое управление через интернет",
            .en: "Remote control over the internet",
        ],
        .myAddressTitle: [
            .uz: "Mening manzilim",
            .ru: "Мой адрес",
            .en: "My address",
        ],
        .myAddressSubtitle: [
            .uz: "Shu manzilni yuborsangiz, sizga ulanadilar",
            .ru: "Отправьте этот адрес — к вам подключатся",
            .en: "Send this address and others can connect to you",
        ],
        .connectionAddressLabel: [
            .uz: "Ulanish manzili",
            .ru: "Адрес подключения",
            .en: "Connection address",
        ],
        .copyButton: [
            .uz: "Nusxa olish",
            .ru: "Копировать",
            .en: "Copy",
        ],
        .shareButton: [
            .uz: "Ulashish",
            .ru: "Поделиться",
            .en: "Share",
        ],
        .newAddressButton: [
            .uz: "Yangi manzil",
            .ru: "Новый адрес",
            .en: "New address",
        ],
        .tunnelStarting: [
            .uz: "Manzil tayyorlanmoqda...",
            .ru: "Адрес подготавливается...",
            .en: "Preparing address...",
        ],
        .connectTitle: [
            .uz: "Boshqa kompyuterga ulanish",
            .ru: "Подключиться к другому компьютеру",
            .en: "Connect to another computer",
        ],
        .connectSubtitle: [
            .uz: "Sizga yuborilgan manzilni qo'ying",
            .ru: "Вставьте адрес, который вам отправили",
            .en: "Paste the address you were sent",
        ],
        .connectionCodeLabel: [
            .uz: "Ulanish manzili",
            .ru: "Адрес подключения",
            .en: "Connection address",
        ],
        .connectionCodePlaceholder: [
            .uz: "masalan: 482 913 507",
            .ru: "например: 482 913 507",
            .en: "e.g. 482 913 507",
        ],
        .connectButton: [
            .uz: "Ulanish",
            .ru: "Подключиться",
            .en: "Connect",
        ],
        .connectingButton: [
            .uz: "Ulanmoqda...",
            .ru: "Подключение...",
            .en: "Connecting...",
        ],
        .connectHint: [
            .uz: "Ulanish shifrlangan. Qarshi tomon so'rovni tasdiqlagach ekran ochiladi.",
            .ru: "Соединение зашифровано. Экран откроется после подтверждения запроса.",
            .en: "The connection is encrypted. The screen opens once the request is confirmed.",
        ],
        .codeNotFoundError: [
            .uz: "Bunday kod topilmadi — kodni tekshiring yoki yangisini so'rang",
            .ru: "Такой код не найден — проверьте его или попросите новый",
            .en: "No one is using this code — check it or ask for a new one",
        ],
        .codeRateLimitedError: [
            .uz: "Juda ko'p noto'g'ri urinish. Bir soatdan keyin qayta urinib ko'ring",
            .ru: "Слишком много неверных попыток. Попробуйте через час",
            .en: "Too many wrong attempts. Try again in an hour",
        ],
        .rendezvousUnavailableError: [
            .uz: "Kod xizmatiga ulanib bo'lmadi. Internetni tekshiring yoki to'liq ulanish manzilini so'rang",
            .ru: "Не удалось связаться со службой кодов. Проверьте интернет или попросите полный адрес",
            .en: "Couldn't reach the code service. Check your internet or ask for the full address",
        ],
        .codeInvalidError: [
            .uz: "Kodni tekshiring — to'liq ulanish kodini kiriting",
            .ru: "Проверьте код — введите полный код подключения",
            .en: "Check the code — enter the full connection code",
        ],
        .connectErrorPrefix: [
            .uz: "Xato: ",
            .ru: "Ошибка: ",
            .en: "Error: ",
        ],
        .connectedBadge: [
            .uz: "Ulandi",
            .ru: "Подключено",
            .en: "Connected",
        ],
        .pingLabel: [
            .uz: "Ping",
            .ru: "Пинг",
            .en: "Ping",
        ],
        .fpsLabel: [
            .uz: "FPS",
            .ru: "FPS",
            .en: "FPS",
        ],
        .sessionEndButton: [
            .uz: "Seansni tugatish",
            .ru: "Завершить сеанс",
            .en: "End session",
        ],
        .timeLabel: [
            .uz: "Vaqt",
            .ru: "Время",
            .en: "Time",
        ],
        .monitoringTitle: [
            .uz: "Kuzatuv",
            .ru: "Мониторинг",
            .en: "Monitoring",
        ],
        .trafficLabel: [
            .uz: "Trafik",
            .ru: "Трафик",
            .en: "Traffic",
        ],
        .screenRecordingRelaunchMessage: [
            .uz: "Ekranni yozib olishga ruxsat bering (Tizim sozlamalari → Maxfiylik va xavfsizlik → Ekranni yozib olish), so'ng ruxsat kuchga kirishi uchun LiteDesk'ni qayta ishga tushiring.",
            .ru: "Разрешите запись экрана (Системные настройки → Конфиденциальность и безопасность → Запись экрана), затем перезапустите LiteDesk, чтобы разрешение заработало.",
            .en: "Allow Screen Recording (System Settings → Privacy & Security → Screen Recording), then restart LiteDesk so the permission takes effect.",
        ],
        .relaunchButton: [
            .uz: "Ilovani qayta ishga tushirish",
            .ru: "Перезапустить приложение",
            .en: "Restart app",
        ],
        .connectionRequestTitle: [
            .uz: "Ulanish so'rovi",
            .ru: "Запрос на подключение",
            .en: "Connection request",
        ],
        .connectionRequestMessage: [
            .uz: "Kimdir sizga ulanishni so'ramoqda. Ruxsat berasizmi?",
            .ru: "Кто-то запрашивает подключение к вам. Разрешить?",
            .en: "Someone is requesting to connect to you. Allow it?",
        ],
        .connectionRequestFromLabel: [
            .uz: "Manba",
            .ru: "Источник",
            .en: "From",
        ],
        .approveConnectionButton: [
            .uz: "Ruxsat berish",
            .ru: "Разрешить",
            .en: "Allow",
        ],
        .declineConnectionButton: [
            .uz: "Rad etish",
            .ru: "Отклонить",
            .en: "Decline",
        ],
        .menuAbout: [
            .uz: "LiteDesk haqida",
            .ru: "О LiteDesk",
            .en: "About LiteDesk",
        ],
        .menuHide: [
            .uz: "LiteDesk'ni yashirish",
            .ru: "Скрыть LiteDesk",
            .en: "Hide LiteDesk",
        ],
        .menuHideOthers: [
            .uz: "Boshqalarni yashirish",
            .ru: "Скрыть остальные",
            .en: "Hide Others",
        ],
        .menuShowAll: [
            .uz: "Hammasini ko'rsatish",
            .ru: "Показать все",
            .en: "Show All",
        ],
        .menuQuit: [
            .uz: "LiteDesk'dan chiqish",
            .ru: "Завершить LiteDesk",
            .en: "Quit LiteDesk",
        ],
        .menuEdit: [
            .uz: "Tahrirlash",
            .ru: "Правка",
            .en: "Edit",
        ],
        .menuUndo: [
            .uz: "Bekor qilish",
            .ru: "Отменить",
            .en: "Undo",
        ],
        .menuRedo: [
            .uz: "Qaytarish",
            .ru: "Повторить",
            .en: "Redo",
        ],
        .menuCut: [
            .uz: "Kesib olish",
            .ru: "Вырезать",
            .en: "Cut",
        ],
        .menuCopy: [
            .uz: "Nusxalash",
            .ru: "Копировать",
            .en: "Copy",
        ],
        .menuPaste: [
            .uz: "Qo'yish",
            .ru: "Вставить",
            .en: "Paste",
        ],
        .menuSelectAll: [
            .uz: "Hammasini belgilash",
            .ru: "Выбрать все",
            .en: "Select All",
        ],
        .menuWindow: [
            .uz: "Oyna",
            .ru: "Окно",
            .en: "Window",
        ],
        .menuMinimize: [
            .uz: "Yig'ish",
            .ru: "Свернуть",
            .en: "Minimize",
        ],
        .menuZoom: [
            .uz: "Kattalashtirish",
            .ru: "Изменить масштаб",
            .en: "Zoom",
        ],
        .menuClose: [
            .uz: "Yopish",
            .ru: "Закрыть",
            .en: "Close",
        ],
        .moveToApplicationsTitle: [
            .uz: "LiteDesk'ni Ilovalar papkasiga sudrang",
            .ru: "Перетащите LiteDesk в папку «Программы»",
            .en: "Drag LiteDesk to the Applications folder",
        ],
        .applicationsFolder: [
            .uz: "Ilovalar",
            .ru: "Программы",
            .en: "Applications",
        ],
        .movingToApplications: [
            .uz: "Ko'chirilmoqda…",
            .ru: "Перемещение…",
            .en: "Moving…",
        ],
        .movedRelaunching: [
            .uz: "Tayyor — qayta ochilmoqda…",
            .ru: "Готово — перезапуск…",
            .en: "Done — reopening…",
        ],
        .notNowButton: [
            .uz: "Keyinroq",
            .ru: "Не сейчас",
            .en: "Not now",
        ],
        .moveToApplicationsFailed: [
            .uz: "Ko'chirib bo'lmadi",
            .ru: "Не удалось переместить",
            .en: "Couldn't move LiteDesk",
        ],
        .relaunchPromptTitle: [
            .uz: "LiteDesk'ni qayta ishga tushiring",
            .ru: "Перезапустите LiteDesk",
            .en: "Restart LiteDesk",
        ],
        .relaunchPromptMessage: [
            .uz: "Ekranni yozib olish ruxsati berildi. U kuchga kirishi uchun LiteDesk'ni qayta ishga tushirish kerak.",
            .ru: "Доступ к записи экрана выдан. Чтобы он заработал, LiteDesk нужно перезапустить.",
            .en: "Screen Recording access was granted. LiteDesk needs to restart for it to take effect.",
        ],
    ]
}
