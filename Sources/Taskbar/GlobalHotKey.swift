import AppKit
import Carbon.HIToolbox

// システム全体のホットキー。NSEvent のグローバルモニタと違ってアクセシビリティ権限を
// 必要とせず、押下イベントを前面アプリへ素通りさせない。
@MainActor
final class GlobalHotKey {
    struct Shortcut {
        let keyCode: UInt32
        let carbonModifiers: UInt32
        let displayName: String

        static let optionSpace = Shortcut(
            keyCode: UInt32(kVK_Space),
            carbonModifiers: UInt32(optionKey),
            displayName: "⌥Space"
        )
    }

    private static let signature = OSType(0x5453_4B50) // 'TSKP'

    let shortcut: Shortcut
    private(set) var isRegistered = false

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private let onPress: () -> Void

    init(shortcut: Shortcut = .optionSpace, onPress: @escaping () -> Void) {
        self.shortcut = shortcut
        self.onPress = onPress
        register()
    }

    func fire() {
        onPress()
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }

        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }

        isRegistered = false
    }

    private func register() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handlerStatus = InstallEventHandler(
            GetEventDispatcherTarget(),
            globalHotKeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )

        guard handlerStatus == noErr else {
            NSLog("Failed to install hot key handler: \(handlerStatus)")
            return
        }

        let registerStatus = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: 1),
            GetEventDispatcherTarget(),
            0,
            &hotKeyRef
        )

        // 他アプリが同じ組み合わせを先に押さえている場合はここで失敗する。
        // 別のキーへ勝手に逃がさず、設定画面で登録できていないことを伝える
        guard registerStatus == noErr else {
            NSLog("Failed to register hot key \(shortcut.displayName): \(registerStatus)")
            RemoveEventHandler(eventHandler)
            eventHandler = nil
            return
        }

        isRegistered = true
    }
}

// Carbon のコールバックは C 関数ポインタのためキャプチャを持てない。
// 呼び出し元はメインスレッドのイベントディスパッチャなので MainActor を仮定できる
private let globalHotKeyEventHandler: EventHandlerUPP = { _, _, userData in
    guard let userData else { return OSStatus(eventNotHandledErr) }

    // 実体は登録元の GlobalHotKey で、アプリの生存期間中ずっと同じ。
    // メインスレッド以外から呼ばれる経路がないため、ポインタの受け渡しは安全
    nonisolated(unsafe) let instancePointer = userData

    return MainActor.assumeIsolated {
        Unmanaged<GlobalHotKey>.fromOpaque(instancePointer).takeUnretainedValue().fire()
        return noErr
    }
}
