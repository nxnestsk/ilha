import Carbon.HIToolbox

/// Atalho global ⌃⌥⌘F. Usa a API de atalhos do sistema, que não precisa de permissões nem lê o teclado.
enum HotKey {
    private static var action: (() -> Void)?
    private static var reference: EventHotKeyRef?

    @discardableResult
    static func register(_ run: @escaping () -> Void) -> Bool {
        action = run
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            HotKey.action?()
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x494C4841), id: 1)
        return RegisterEventHotKey(UInt32(kVK_ANSI_F), UInt32(controlKey | optionKey | cmdKey), id,
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }
}
