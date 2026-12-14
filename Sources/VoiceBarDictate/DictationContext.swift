import AppKit
import ApplicationServices
import Carbon

/// A single, time-bounded Accessibility read. Raw text never leaves this worker.
struct DictationContext {
    private let deadline = ContinuousClock.now + .milliseconds(300)
    private var expired: Bool { Task.isCancelled || ContinuousClock.now >= deadline }

    @MainActor
    static func vocabulary(for preferences: GeminiPreferences, pid: pid_t?, hints: VocabularyHints = .init()) async -> GeminiVocabulary {
        guard preferences.useField || preferences.useWindow,
              let pid, pid != ProcessInfo.processInfo.processIdentifier,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return preferences.vocabulary(hints: hints) }

        let terms = await read(pid: pid, preferences: preferences, hints: hints)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              !IsSecureEventInputEnabled() else { return preferences.vocabulary(hints: hints) }
        return terms
    }

    // Keep synchronous cross-process AX calls off the main actor and the audio thread.
    private static func read(pid: pid_t, preferences: GeminiPreferences, hints: VocabularyHints) async -> GeminiVocabulary {
        let reader = DictationContext()
        let app = AXUIElementCreateApplication(pid)
        guard let focus = reader.element(app, kAXFocusedUIElementAttribute),
              let role = reader.attribute(focus, kAXRoleAttribute) as? String,
              !reader.isProtected(focus, role: role) else { return preferences.vocabulary(hints: hints) }

        var field = ""
        if preferences.useField, [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) {
            field = reader.nearbyText(focus)
        }

        var labels: [String] = []
        if preferences.useWindow, let window = reader.element(app, kAXFocusedWindowAttribute),
           let bounds = reader.frame(window) {
            labels = reader.visibleLabels(window: window, bounds: bounds, excluding: focus)
        }
        return preferences.vocabulary(field: field, window: labels, hints: hints)
    }

    private func attribute(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
        guard !expired else { return nil }
        AXUIElementSetMessagingTimeout(item, 0.04)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func element(_ item: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(item, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func isProtected(_ item: AXUIElement, role: String) -> Bool {
        let subrole = attribute(item, kAXSubroleAttribute) as? String
        return role == kAXSecureTextFieldSubrole || subrole == kAXSecureTextFieldSubrole
            || attribute(item, "AXProtectedContent") as? Bool == true
    }

    static func nearbyRange(selection: CFRange, length: Int) -> CFRange? {
        guard selection.location >= 0, selection.location <= length, selection.length >= 0 else { return nil }
        let start = max(0, selection.location - 1_200)
        let count = min(length - start, selection.location - start + 800)
        return count > 0 ? CFRange(location: start, length: count) : nil
    }

    private func nearbyText(_ item: AXUIElement) -> String {
        let length = attribute(item, kAXNumberOfCharactersAttribute) as? Int
        if let length, let value = attribute(item, kAXSelectedTextRangeAttribute),
           CFGetTypeID(value) == AXValueGetTypeID() {
            var selection = CFRange()
            if AXValueGetValue(value as! AXValue, .cfRange, &selection),
               var range = Self.nearbyRange(selection: selection, length: length),
               let parameter = AXValueCreate(.cfRange, &range), !expired {
                var output: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(
                    item, kAXStringForRangeParameterizedAttribute as CFString, parameter, &output
                ) == .success, let text = output as? String {
                    return String(text.prefix(2_000))
                }
            }
        }
        // Some editors expose only AXValue. Never request an entire large document as a fallback.
        guard let length, (1...2_000).contains(length), let text = attribute(item, kAXValueAttribute) as? String,
              text.utf16.count <= 2_000 else { return "" }
        return text
    }

    private func frame(_ item: AXUIElement) -> CGRect? {
        guard let position = attribute(item, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(item, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size) else { return nil }
        return rect
    }

    /// Only collect static text inside the focused window. Skip every editable subtree,
    /// including the current field, which has its own independent opt-in.
    private func visibleLabels(window: AXUIElement, bounds: CGRect, excluding focus: AXUIElement) -> [String] {
        var labels: [String] = []
        var stack = [(window, bounds)]
        var remaining = 180
        while let (item, clip) = stack.popLast(), remaining > 0, !expired, labels.count < 60 {
            remaining -= 1
            guard let role = attribute(item, kAXRoleAttribute) as? String,
                  ![kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, kAXMenuBarRole, kAXToolbarRole].contains(role),
                  !isProtected(item, role: role), attribute(item, "AXHidden") as? Bool != true,
                  attribute(item, "AXEditable") as? Bool != true else { continue }
            if role == kAXStaticTextRole {
                guard !CFEqual(item, focus), let rect = frame(item), clip.intersects(rect),
                      let text = attribute(item, kAXValueAttribute) as? String else { continue }
                labels.append(String(text.prefix(500)))
                continue
            }
            let childClip = role == kAXScrollAreaRole ? clip.intersection(frame(item) ?? .null) : clip
            guard !childClip.isEmpty else { continue }
            for name in [kAXVisibleChildrenAttribute, kAXChildrenAttribute] where !expired {
                var children: CFArray?
                if AXUIElementCopyAttributeValues(item, name as CFString, 0, 60, &children) == .success,
                   let items = children as? [AXUIElement] {
                    stack.append(contentsOf: items.reversed().map { ($0, childClip) })
                    break
                }
            }
        }
        return labels
    }
}
