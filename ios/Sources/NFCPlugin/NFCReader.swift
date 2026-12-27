import Foundation
import CoreNFC
// swiftlint:disable:next type_body_length
@objc public class NFCReader: NSObject, NFCTagReaderSessionDelegate, NFCNDEFReaderSessionDelegate {
    public func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {
        // Intentionally left blank; no special handling needed when tag session becomes active.
    }
    private enum ReaderMode {
        case fullTag
        case limitedTag
        case ndefFallback

        var alertSuffix: String {
            switch self {
            case .fullTag:
                return "."
            case .limitedTag:
                return " (compatibility mode)."
            case .ndefFallback:
                return " (NDEF mode)."
            }
        }

        var metadataValue: String {
            switch self {
            case .fullTag:
                return "full"
            case .limitedTag:
                return "compat"
            case .ndefFallback:
                return "ndef"
            }
        }
    }

    // Both Core NFC sessions and the plugin use the main queue. Only the current
    // session may deliver a result, report an error or schedule another attempt.
    private var activeSession: NFCReaderSession?
    private var readerMode: ReaderMode = .fullTag
    private var autoRestartWorkItem: DispatchWorkItem?
    private var entitlementFailureDetected = false
    private var lastFallbackSignature: (mode: ReaderMode, reason: String?)?

    /// Texts the app shows below the system title of the scan sheet, set for every scan. A missing text keeps the
    /// English default of the plugin.
    private var promptText: String?
    private var successText: String?
    private var multipleTagsText: String?
    private var readErrorText: String?

    public var onNDEFMessageReceived: (([NFCNDEFMessage], [String: Any]?) -> Void)?
    public var onError: ((Error) -> Void)?

    /// Replaces the texts of the scan sheet for the next scan. Empty or missing texts keep the plugin defaults.
    public func setMessages(prompt: String?, success: String?, multipleTags: String?, readError: String?) {
        promptText = Self.nonEmpty(prompt)
        successText = Self.nonEmpty(success)
        multipleTagsText = Self.nonEmpty(multipleTags)
        readErrorText = Self.nonEmpty(readError)
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text, !text.isEmpty else { return nil }
        return text
    }

    /// Text shown while the sheet waits for a tag. The app text has no mode suffix, which only helps when debugging.
    private func promptMessage() -> String {
        return promptText ?? ("Hold your iPhone near the NFC tag" + readerMode.alertSuffix)
    }

    /// Text shown after a tag was read and delivered to the app.
    private func successMessage(_ defaultText: String) -> String {
        return successText ?? defaultText
    }

    /// Text shown while more than one tag is in the field.
    private func multipleTagsMessage(_ defaultText: String) -> String {
        return multipleTagsText ?? defaultText
    }

    /// Text shown when a tag was detected but could not be read. The app receives the detailed error separately.
    private func readErrorMessage(_ defaultText: String) -> String {
        return readErrorText ?? defaultText
    }

    @objc public func setPreferredReaderMode(_ rawMode: String?) {
        guard let rawMode = rawMode?.lowercased() else { return }
        switch rawMode {
        case "full", "advanced", "forcefull":
            readerMode = .fullTag
            entitlementFailureDetected = false
            lastFallbackSignature = nil
        case "compat", "compatibility", "limited":
            readerMode = .limitedTag
            lastFallbackSignature = nil
        case "ndef":
            readerMode = .ndefFallback
            lastFallbackSignature = nil
        case "auto":
            if entitlementFailureDetected {
                if readerMode == .fullTag {
                    readerMode = .limitedTag
                }
            } else {
                readerMode = .fullTag
                lastFallbackSignature = nil
            }
        default:
            break
        }
        if readerMode == .fullTag {
            lastFallbackSignature = nil
        }
    }

    @objc public func startScanning() {
        cancelScanning()
        guard NFCNDEFReaderSession.readingAvailable else { return }
        if readerMode != .fullTag {
            let reason = entitlementFailureDetected ? "missing-entitlement" : nil
            emitFallbackMetadata(for: readerMode, reason: reason)
        }
        startCurrentModeSession()
    }

    @objc public func cancelScanning() {
        autoRestartWorkItem?.cancel()
        autoRestartWorkItem = nil
        let previous = activeSession
        activeSession = nil
        lastFallbackSignature = nil
        previous?.invalidate()
    }

    // Core NFC uses the same cancellation code for the sheet's Cancel button and
    // invalidate(). Detach before ending a session ourselves so its callback is ignored.
    private func detach(_ session: NFCReaderSession) -> Bool {
        guard session === activeSession else { return false }
        activeSession = nil
        lastFallbackSignature = nil
        return true
    }

    public func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        guard detach(session) else { return }
        if let nfcError = error as? NFCReaderError, handleEntitlementOrSystemErrors(nfcError) {
            return
        }
        onError?(error)
    }

    private func startCurrentModeSession() {
        switch readerMode {
        case .fullTag:
            beginTagSession(pollingOption: [.iso14443, .iso15693, .iso18092])
        case .limitedTag:
            // Only FeliCa (iso18092) needs additional Info.plist configuration; ISO 15693 tags such as NXP ICODE
            // access chips can still be read in this mode.
            beginTagSession(pollingOption: [.iso14443, .iso15693])
        case .ndefFallback:
            beginNDEFFallbackSession()
        }
    }

    private func beginTagSession(pollingOption: NFCTagReaderSession.PollingOption) {
        guard NFCTagReaderSession.readingAvailable,
              let session = NFCTagReaderSession(pollingOption: pollingOption, delegate: self, queue: .main) else {
            print("[NFC] Tag reader session unavailable.")
            return
        }
        session.alertMessage = promptMessage()
        activeSession = session
        session.begin()
    }

    private func beginNDEFFallbackSession() {
        guard NFCNDEFReaderSession.readingAvailable else { return }
        let session = NFCNDEFReaderSession(delegate: self, queue: .main, invalidateAfterFirstRead: false)
        session.alertMessage = promptText ?? "Hold your iPhone near the NFC tag. (NDEF mode)"
        activeSession = session
        session.begin()
    }

    private func scheduleRestart(after delay: TimeInterval = 0.25) {
        autoRestartWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.autoRestartWorkItem = nil
            self.startCurrentModeSession()
        }
        autoRestartWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func emitFallbackMetadata(for mode: ReaderMode, reason: String? = nil) {
        guard mode != .fullTag else { return }
        if let last = lastFallbackSignature, last.mode == mode, last.reason == reason {
            return
        }
        lastFallbackSignature = (mode, reason)

        var metadata: [String: Any] = [
            "fallback": true,
            "fallbackMode": mode.metadataValue
        ]
        if let reason = reason {
            metadata["reason"] = reason
        }
        onNDEFMessageReceived?([], metadata)
    }

    private func handleEntitlementOrSystemErrors(_ error: NFCReaderError) -> Bool {
        let description = error.localizedDescription.lowercased()

        if description.contains("missing required entitlement") || error.code == .readerErrorSecurityViolation {
            if readerMode == .fullTag {
                print("[NFC] Missing advanced tag entitlement detected -> switching to compatibility mode")
                readerMode = .limitedTag
                entitlementFailureDetected = true
                emitFallbackMetadata(for: readerMode, reason: "missing-entitlement")
                scheduleRestart()
                return true
            }

            if readerMode == .limitedTag {
                print("[NFC] Compatibility mode also unavailable -> falling back to NDEF session")
                readerMode = .ndefFallback
                entitlementFailureDetected = true
                emitFallbackMetadata(for: readerMode, reason: "missing-entitlement")
                scheduleRestart()
                return true
            }
        }

        if description.contains("system resource unavailable") || error.code == .readerSessionInvalidationErrorSystemIsBusy {
            print("[NFC] System resource unavailable; retrying current reader mode")
            scheduleRestart(after: 0.35)
            return true
        }

        return false
    }

    // MARK: - NFCNDEFReaderSessionDelegate
    public func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        guard detach(session) else { return }
        onError?(error)
    }

    public func readerSessionDidBecomeActive(_ session: NFCNDEFReaderSession) {
        guard session === activeSession else { return }
        let reason = entitlementFailureDetected ? "missing-entitlement" : nil
        emitFallbackMetadata(for: .ndefFallback, reason: reason)
    }

    public func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
        guard session === activeSession else { return }
        if tags.count > 1 {
            session.alertMessage = multipleTagsMessage("More than one tag detected. Please try again.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard session === self.activeSession else { return }
                session.restartPolling()
            }
            return
        }
        guard let tag = tags.first else { return }
        session.connect(to: tag) { error in
            guard session === self.activeSession else { return }
            if let error = error {
                self.fail(session, message: "Unable to connect to tag.", error: error)
                return
            }
            self.readNDEF(from: tag, session: session, tagInfo: nil)
        }
    }

    // The legacy delegate has no tag information.
    public func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        if !messages.isEmpty {
            finish(session, messages: messages, tagInfo: nil)
        }
    }

    // MARK: - NFCTagReaderSessionDelegate
    public func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard session === activeSession else { return }
        if tags.count > 1 {
            session.alertMessage = multipleTagsMessage("More than one tag detected. Please remove extra tags and try again.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard session === self.activeSession else { return }
                session.restartPolling()
            }
            return
        }
        guard let tag = tags.first else {
            fail(session, message: "No tag found.")
            return
        }
        session.connect(to: tag) { error in
            guard session === self.activeSession else { return }
            if let error = error {
                self.fail(session, message: "Unable to connect to tag.", error: error)
                return
            }

            let info = self.extractTagInfo(from: tag)
            switch tag {
            case .miFare(let tag):
                self.readNDEF(from: tag, session: session, tagInfo: info)
            case .feliCa(let tag):
                self.readNDEF(from: tag, session: session, tagInfo: info)
            case .iso15693(let tag):
                self.readNDEF(from: tag, session: session, tagInfo: info)
            case .iso7816(let tag):
                self.readNDEF(from: tag, session: session, tagInfo: info)
            @unknown default:
                self.finish(session, messages: [], tagInfo: info)
            }
        }
    }

    private func extractTagInfo(from tag: NFCTag) -> [String: Any] {
        var tagInfo: [String: Any] = [:]
        var techTypes: [String] = []
        var uid: String = ""

        switch tag {
        case .iso7816(let iso7816Tag):
            uid = iso7816Tag.identifier.map { String(format: "%02X", $0) }.joined()
            techTypes.append("ISO7816")
            tagInfo["type"] = "ISO7816"

        case .miFare(let miFareTag):
            uid = miFareTag.identifier.map { String(format: "%02X", $0) }.joined()
            techTypes.append("MiFare")
            tagInfo["type"] = "MiFare"

        case .feliCa(let feliCaTag):
            uid = feliCaTag.currentIDm.map { String(format: "%02X", $0) }.joined()
            techTypes.append("FeliCa")
            tagInfo["type"] = "FeliCa"

        case .iso15693(let iso15693Tag):
            uid = iso15693Tag.identifier.map { String(format: "%02X", $0) }.joined()
            techTypes.append("ISO15693")
            tagInfo["type"] = "ISO15693"

        @unknown default:
            techTypes.append("Unknown")
            tagInfo["type"] = "Unknown"
        }

        tagInfo["uid"] = uid
        tagInfo["techTypes"] = techTypes

        return tagInfo
    }

    // MARK: - Shared read and completion paths
    private func readNDEF(from tag: NFCNDEFTag, session: NFCReaderSession, tagInfo: [String: Any]?) {
        tag.queryNDEFStatus { status, capacity, error in
            guard session === self.activeSession else { return }
            if let error = error {
                let message = tagInfo == nil ? "Unable to query the NDEF status of tag." : "Unable to query NDEF status of tag."
                self.fail(session, message: message, error: error)
                return
            }
            if status == .notSupported {
                if let tagInfo = tagInfo {
                    self.finish(session, messages: [], tagInfo: tagInfo)
                } else {
                    self.fail(session, message: "Tag is not NDEF compliant.")
                }
                return
            }

            var info = tagInfo
            info?["maxSize"] = capacity
            info?["isWritable"] = status == .readWrite
            tag.readNDEF { message, error in
                guard session === self.activeSession else { return }
                if let error = error {
                    // Core NFC can report a blank NDEF tag as a zero-length read error.
                    // Keep the UID and capacity available for the ID fallback.
                    if (error as? NFCReaderError)?.code == .ndefReaderSessionErrorZeroLengthMessage {
                        self.finish(session, messages: [], tagInfo: info)
                        return
                    }
                    let text = tagInfo == nil ? "Failed to read NDEF message." : "Failed to read NDEF from tag."
                    self.fail(session, message: text, error: error)
                    return
                }
                let messages = message.flatMap { $0.records.isEmpty ? nil : [$0] } ?? []
                self.finish(session, messages: messages, tagInfo: info)
            }
        }
    }

    private func finish(_ session: NFCReaderSession, messages: [NFCNDEFMessage], tagInfo: [String: Any]?) {
        guard detach(session) else { return }
        let emptyText = tagInfo == nil ? "No NDEF message found." : "Tag detected but no NDEF message found."
        let foundText = messages.count == 1 ? "Found 1 NDEF message." : "Found \(messages.count) NDEF messages."
        session.alertMessage = successMessage(messages.isEmpty ? emptyText : foundText)
        session.invalidate()
        onNDEFMessageReceived?(messages, tagInfo)
    }

    private func fail(_ session: NFCReaderSession, message: String, error: Error? = nil) {
        guard detach(session) else { return }
        session.invalidate(errorMessage: readErrorMessage(message))
        onError?(error ?? NSError(domain: "NFCPlugin", code: 0, userInfo: [NSLocalizedDescriptionKey: message]))
    }
}
