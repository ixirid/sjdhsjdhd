import CoreNFC

/// Чтение метки по UID. Универсальный режим (TAG): MIFARE/NTAG/DESFire, банковские ISO 7816, ISO 15693, FeliCa.
/// Режим NDEF: только метки с NDEF. Переключатель: UserDefaults "nfcUniversal" (по умолчанию включён).
final class NFCReader: NSObject, NFCNDEFReaderSessionDelegate, NFCTagReaderSessionDelegate {
    private var ndefSession: NFCNDEFReaderSession?
    private var tagSession: NFCTagReaderSession?
    private var handler: ((String) -> Void)?
    var onError: ((String) -> Void)?
    var onEnd: (() -> Void)?

    private var active: Bool { ndefSession != nil || tagSession != nil }

    func start(_ onUID: @escaping (String) -> Void) {
        guard !active else { return }
        handler = onUID
        if UserDefaults.standard.object(forKey: "nfcUniversal") as? Bool ?? true {
            guard NFCTagReaderSession.readingAvailable else { onError?("NFC недоступен"); onEnd?(); return }
            tagSession = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693, .iso18092],
                                             delegate: self, queue: .main)
            tagSession?.alertMessage = "Приложите карту или метку к верху телефона"
            tagSession?.begin()
        } else {
            guard NFCNDEFReaderSession.readingAvailable else { onError?("NFC недоступен"); onEnd?(); return }
            ndefSession = NFCNDEFReaderSession(delegate: self, queue: .main, invalidateAfterFirstRead: false)
            ndefSession?.alertMessage = "Приложите метку к верху телефона"
            ndefSession?.begin()
        }
    }

    func stop() {
        ndefSession?.invalidate(); ndefSession = nil
        tagSession?.invalidate(); tagSession = nil
    }

    private func finish(_ id: Data) {
        handler?(id.map { String(format: "%02X", $0) }.joined())
    }

    private func report(_ error: Error) {
        let e = error as NSError
        if e.code != 200 && e.code != 201 { onError?("NFC ошибка \(e.code): \(e.localizedDescription)") }
    }

    // MARK: TAG-сессия (все типы)
    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        tagSession = nil
        report(error)
        onEnd?()
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard let tag = tags.first else { return }
        let id: Data
        switch tag {
        case .miFare(let t): id = t.identifier
        case .iso7816(let t): id = t.identifier
        case .iso15693(let t): id = t.identifier
        case .feliCa(let t): id = t.currentIDm
        @unknown default: return
        }
        tagSession = nil
        finish(id)
        session.invalidate()
        onEnd?()
    }

    // MARK: NDEF-сессия
    func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        ndefSession = nil
        report(error)
        onEnd?()
    }

    func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {}

    func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
        guard let tag = tags.first else { return }
        var id: Data?
        if let t = tag as? NFCMiFareTag { id = t.identifier }
        else if let t = tag as? NFCISO7816Tag { id = t.identifier }
        else if let t = tag as? NFCISO15693Tag { id = t.identifier }
        else if let t = tag as? NFCFeliCaTag { id = t.currentIDm }
        guard let id = id else { session.invalidate(errorMessage: "Метка не поддерживается"); return }
        ndefSession = nil
        finish(id)
        session.invalidate()
        onEnd?()
    }
}
